#!/usr/bin/env pwsh
#Requires -Version 7.0

<#
.SYNOPSIS
    Lists episodes that Jellyfin knows are missing from your collection.

.DESCRIPTION
    When "Display missing episodes within seasons" is enabled on a TV library,
    Jellyfin creates a virtual placeholder item (LocationType = Virtual) for every
    episode the metadata provider (TheTVDB/TMDB) lists but that you don't have a
    file for. These are the episodes Jellyfin shows greyed-out in the UI.

    This script queries exactly those items via the API and prints them grouped by
    series and season. Specials (season 0) are excluded by default.

    Note on movies: Jellyfin does NOT track missing movies (sequels/"part 2"). A
    movie is a standalone item, not part of a provider-defined ordered list the way
    a series' episodes are, so Jellyfin never creates virtual "missing movie" items.
    Finding missing sequels needs an external source (TMDB collections, i.e. what
    Radarr does) and is out of scope here.

    ServerUrl and ApiKey are read from jf-lint-config.ps1 (or -ConfigPath)
    and can be overridden per parameter.

.PARAMETER ServerUrl
    URL of the Jellyfin server. Overrides the value from the config.

.PARAMETER ApiKey
    Jellyfin API key. Overrides the value from the config.

.PARAMETER ConfigPath
    Path to the config PS1. Default: jf-lint-config.ps1 next to the script.

.PARAMETER IncludeSpecials
    Also list missing specials (season 0). Off by default.

.PARAMETER OutView
    How to present the result:
      Console  - grouped console output (default).
      GridView - interactive Out-GridView window (sortable/filterable, flat).
      WPF       - a window with per-series groups you can expand/collapse.

.PARAMETER SequentialScans
    WPF only. Load the tabs one after another instead of all at once. Each tab then
    has the server to itself, so the times printed to the console say what a scan
    costs on its own - normally they overlap and slow each other down. Slower in
    total; meant for measuring, not for everyday use.

.EXAMPLE
    ./jf-lint.ps1

.EXAMPLE
    ./jf-lint.ps1 -IncludeSpecials

.EXAMPLE
    ./jf-lint.ps1 -OutView GridView

.EXAMPLE
    ./jf-lint.ps1 -OutView WPF

.EXAMPLE
    ./jf-lint.ps1 -OutView WPF -SequentialScans
    Loads the tabs one after another. The console then shows what each scan costs
    without the others competing for the server.

.NOTES
    The version is $script:Version below - one place, so it cannot drift from what
    the window title shows.
    Requires: PowerShell 7+, "Display missing episodes within seasons" enabled on
    the TV library and a metadata refresh so the virtual items exist.
#>

[CmdletBinding()]
param(
    [string]$ServerUrl,
    [string]$ApiKey,
    [string]$ConfigPath,
    [switch]$IncludeSpecials,
    # WPF only: load the tabs one after another instead of all at once, so the times
    # printed to the console show what a scan costs without the others competing.
    [switch]$SequentialScans,
    # Two-letter UI language, e.g. 'en' or 'de'. Default: the system's UI language,
    # falling back to English when there is no matching file in lang/.
    [string]$Language,
    [ValidateSet('Console', 'GridView', 'WPF')]
    [string]$OutView = 'Console'
)

# Reading an unset variable or a property that is not there becomes an error instead of
# a silent $null. Set once per RUNSPACE, not once per file: the WPF window and each of
# the six scans run in their own runspace, and a runspace starts without it - so the
# same line appears at the top of those scriptblocks as well. Without it there, the
# strictness would stop exactly where most of the code lives.
Set-StrictMode -Version Latest

# The single place the version is written down. It goes into the window title, so a
# screenshot says which build it came from. Keep it in step with the top heading of
# CHANGELOG.md; the comment-based help above deliberately carries no second copy.
$script:Version = '1.5.0'

# Jellyfin OMITS a property instead of sending it as null, and the config object only
# carries the keys someone actually wrote. Under StrictMode a plain $item.Foo is
# therefore an error for every object that happens not to carry Foo - which is exactly
# what the code always meant by "$null if it is not there". This says that out loud.
function Get-Prop($Object, [string]$Name)
{
    if ($null -eq $Object) { return $null }
    $prop = $Object.PSObject.Properties[$Name]
    if ($prop) { return $prop.Value }
    return $null
}

# ----------------------------------------------------------------------
# Show the rows in a WPF window with per-series groups you can expand/collapse.
# WPF requires an STA thread; pwsh runs MTA by default, so the window is built
# and shown in a dedicated STA runspace. The type-in filter narrows by series.
# ----------------------------------------------------------------------
function Show-MissingWpf
{
    param(
        [string]$Title,
        [string]$ServerUrl,
        [string]$ApiKey,
        [string]$UserId,
        [string]$ServerId,
        [object[]]$PathMappings,
        [string[]]$MediaFolders,
        [string]$EverythingPath,
        [string]$StatePath,
        [string]$OkListPath,
        [string]$IconPath,
        [hashtable]$Lang,
        [hashtable]$LangEn,
        [switch]$IncludeSpecials,
        [switch]$SequentialScans
    )

    $sta = {
        param($Title, $ServerUrl, $ApiKey, $UserId, $ServerId, $PathMappings, $EverythingPath, $StatePath, $IconPath, $OkListPath, $IncludeSpecials, $Lang, $LangEn, $MediaFolders, $SequentialScans)
        Set-StrictMode -Version Latest
        # Both lines, per runspace - a runspace inherits NEITHER of them. Without 'Stop' a
        # StrictMode violation is a non-terminating error: the statement is skipped, the code
        # runs on, and the result is quietly wrong. That is how a broken state file went
        # unnoticed here - ConvertFrom-Json left an error behind, $st stayed $null, and the
        # catch never fired. Every scan block already sets both; this scope, where most of the
        # code lives, was the one that did not.
        $ErrorActionPreference = 'Stop'

        # The file-scope Get-Prop cannot be used here - functions do not travel into a
        # runspace - so this scope gets its own. Needed wherever one piece of code sees rows
        # from SEVERAL tabs: their shapes differ, and under StrictMode reading a field the row
        # does not carry is an error, not a $null. That is how Ctrl+D on tab 2 killed the
        # window: the shared diagnosis ends with $sel[0].Folder, and tab 2's rows carry File
        # and Series but no Folder.
        function Get-Prop($Object, [string]$Name)
        {
            if ($null -eq $Object) { return $null }
            $prop = $Object.PSObject.Properties[$Name]
            if ($prop) { return $prop.Value }
            return $null
        }

        Add-Type -AssemblyName PresentationFramework
        # A real CLR type for the sort ComboBox items: WPF data-binding to
        # PSCustomObject is unreliable, so the Icon/Label bind to this instead.
        if (-not ('WpfSortOption' -as [type])) {
            Add-Type -TypeDefinition 'public class WpfSortOption { public string Icon { get; set; } public string Label { get; set; } public override string ToString(){ return Label; } }'
        }
        $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }

        # Translate a Jellyfin (server-side) path back to a Windows path using the
        # configured mappings, so Explorer can open it. Longest matching prefix wins.
        function ConvertTo-LocalPath($JellyfinPath, $Mappings)
        {
            $norm = $JellyfinPath.Replace('\', '/')
            $best = $null; $len = -1
            foreach ($m in $Mappings)
            {
                $jf = $m.JellyfinPath.Replace('\', '/').TrimEnd('/')
                if ($norm -ieq $jf -or $norm.StartsWith("$jf/", [System.StringComparison]::OrdinalIgnoreCase))
                {
                    if ($jf.Length -gt $len) { $best = $m; $len = $jf.Length }
                }
            }
            if (-not $best) { return $null }
            $rest = $norm.Substring($len)
            return ($best.LocalPath.TrimEnd('\') + $rest).Replace('/', '\')
        }

        # The UI strings sit in the XAML as double-brace placeholders and are filled in below
        # from the language table (lang/<culture>.json, falling back to lang/en.json).
        $xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Height="720" Width="900" WindowStartupLocation="CenterScreen">
    <Window.Resources>
        <!-- Cell text: cut off with an ellipsis instead of mid-character, and hand the
             full value over as a tooltip. Applied to every DataGridTextColumn from code
             after loading (see $cell_text_style), so a column added later gets it too.
             WPF has no "tooltip only when actually trimmed": TextBlock.IsTextTrimmed does
             not exist here (measured on .NET 10 - only TextTrimming does), and a fading
             edge would need an OpacityMask that REPLACES the ellipsis and would blur
             short text as well. So: ellipsis everywhere, tooltip everywhere. -->
        <Style x:Key="CellText" TargetType="TextBlock">
            <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
            <Setter Property="ToolTip" Value="{Binding RelativeSource={RelativeSource Self}, Path=Text}"/>
        </Style>
        <!-- The group header of a one-level grouped grid: always expanded, because a
             collapsed group would hide the very thing its tab is for. Kept here rather
             than inline per grid - it was 22 lines of copy-paste, and four more tabs
             would have made five copies to keep in step. The older tabs still carry
             their own inline copy; only the tabs written since use this one. -->
        <!-- The two halves of a toolbar button. They need VerticalAlignment="Center"
             EXPLICITLY: a horizontal StackPanel stretches its children, and a stretched
             TextBlock draws its text at the top of the space it got. The glyph font and the
             UI font have different ascents, so the two boxes come out different heights and
             the icon sits visibly higher than its label. Centring both lines them up.
             As styles rather than 16 repeated attributes, so the font, the gap and the
             alignment are each written down once. -->
        <Style x:Key="ToolbarIcon" TargetType="TextBlock">
            <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Margin" Value="0,0,4,0"/>
        </Style>
        <Style x:Key="ToolbarLabel" TargetType="TextBlock">
            <Setter Property="VerticalAlignment" Value="Center"/>
        </Style>
        <Style x:Key="GroupExpander" TargetType="{x:Type GroupItem}">
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="{x:Type GroupItem}">
                        <Expander IsExpanded="True" Margin="0,1,0,0">
                            <Expander.Header>
                                <TextBlock Text="{Binding Name}" FontWeight="Bold"/>
                            </Expander.Header>
                            <ItemsPresenter/>
                        </Expander>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>
    <DockPanel Margin="6">
        <DockPanel.LayoutTransform>
            <ScaleTransform x:Name="Zoom" ScaleX="1" ScaleY="1"/>
        </DockPanel.LayoutTransform>
        <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
            <TextBlock x:Name="Zoom_Label" DockPanel.Dock="Right" Text="100 %"
                       VerticalAlignment="Center" Margin="8,0,4,0" Foreground="Gray"/>
            <ToolBarTray IsLocked="True">
                <ToolBar>
                    <Button x:Name="Btn_Refresh" ToolTip="{{ToolbarRefreshAllTip}}">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource ToolbarIcon}" Text="&#xE72C;"/>
                            <TextBlock Style="{StaticResource ToolbarLabel}" Text="{{ToolbarRefreshAll}}"/>
                        </StackPanel>
                    </Button>
                    <Button x:Name="Btn_Refresh_Tab" ToolTip="{{ToolbarRefreshTabTip}}">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource ToolbarIcon}" Text="&#xE895;"/>
                            <TextBlock Style="{StaticResource ToolbarLabel}" Text="{{ToolbarRefreshTab}}"/>
                        </StackPanel>
                    </Button>
                    <Separator/>
                    <Button x:Name="Btn_Open_Folder" ToolTip="{{ToolbarOpenFolder}}">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource ToolbarIcon}" Text="&#xE838;"/>
                            <TextBlock Style="{StaticResource ToolbarLabel}" Text="{{ToolbarOpenFolder}}"/>
                        </StackPanel>
                    </Button>
                    <Button x:Name="Btn_Copy_Folder" ToolTip="{{ToolbarCopyFolder}}">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource ToolbarIcon}" Text="&#xE8C8;"/>
                            <TextBlock Style="{StaticResource ToolbarLabel}" Text="{{ToolbarCopyFolder}}"/>
                        </StackPanel>
                    </Button>
                    <Separator/>
                    <Button x:Name="Btn_Open_Url" ToolTip="{{ToolbarOpenUrlTip}}">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource ToolbarIcon}" Text="&#xE774;"/>
                            <TextBlock Style="{StaticResource ToolbarLabel}" Text="{{ToolbarOpenUrl}}"/>
                        </StackPanel>
                    </Button>
                    <Button x:Name="Btn_Copy_Url" ToolTip="{{ToolbarCopyUrlTip}}">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource ToolbarIcon}" Text="&#xE71B;"/>
                            <TextBlock Style="{StaticResource ToolbarLabel}" Text="{{ToolbarCopyUrl}}"/>
                        </StackPanel>
                    </Button>
                    <Separator/>
                    <Button x:Name="Btn_Everything_Series" ToolTip="{{ToolbarEverythingSeriesTip}}">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource ToolbarIcon}" Text="&#xE721;"/>
                            <TextBlock Style="{StaticResource ToolbarLabel}" Text="{{ToolbarEverythingSeries}}"/>
                        </StackPanel>
                    </Button>
                    <Button x:Name="Btn_Everything_Season" ToolTip="{{ToolbarEverythingSeasonTip}}">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource ToolbarIcon}" Text="&#xE721;"/>
                            <TextBlock Style="{StaticResource ToolbarLabel}" Text="{{ToolbarEverythingSeason}}"/>
                        </StackPanel>
                    </Button>
                </ToolBar>
            </ToolBarTray>
        </DockPanel>
        <TextBlock x:Name="Status" DockPanel.Dock="Bottom" Margin="2,4,2,0"
                   Foreground="Gray" TextTrimming="CharacterEllipsis"
                   Text="{{TabMissingHint}}"/>
        <Grid>
        <TabControl x:Name="Tabs">
            <!-- Tab 1: the virtual "missing" episodes (grouped series > season). -->
            <TabItem x:Name="Tab_Missing" Header="{{TabMissingHeader}}">
                <DockPanel Margin="4">
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SortLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <ComboBox x:Name="Sort" Width="230" DockPanel.Dock="Left">
                            <ComboBox.ItemTemplate>
                                <DataTemplate>
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock FontFamily="Segoe MDL2 Assets" Text="{Binding Icon}" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                        <TextBlock Text="{Binding Label}"/>
                                    </StackPanel>
                                </DataTemplate>
                            </ComboBox.ItemTemplate>
                        </ComboBox>
                        <TextBox x:Name="Filter_Missing" Margin="8,0,0,0" Padding="4"/>
                    </DockPanel>
                    <!-- IsVirtualizingWhenGrouping is REQUIRED here: WPF turns UI virtualization
                         OFF for a grouped ItemsControl by default, and grouping these ~5k rows
                         then took 9.2 s instead of 1.2 s. Same on the other grouped grids. -->
                    <!-- The groups of this tab start COLLAPSED, and a DataGrid measures its scroll extent
                         from its ROWS - with none realized it reports ~72 px and hides the horizontal
                         scrollbar, so the right-hand column headers cannot be reached at all, let alone
                         dragged. Measured: extent 72 collapsed against 902 expanded. This wrapper scrolls
                         instead; the grid keeps its own vertical scrolling and its virtualization
                         (measured: 0 of 2000 rows realized while collapsed). -->
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Missing" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserSortColumns="False" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.Columns>
                                <!-- MinWidth is required: with groups collapsed at load, the DataGrid
                                     realizes no rows and otherwise collapses every column to the 20px
                                     default minimum when expanded. MinWidth keeps the intended sizes. -->
                                <DataGridTextColumn Header="{{ColEpisode}}" Binding="{Binding Code}" Width="100" MinWidth="100"/>
                                <DataGridTextColumn Header="{{ColTitle}}" Binding="{Binding Title}" Width="700" MinWidth="300"/>
                                <DataGridTextColumn Header="{{ColAired}}" Binding="{Binding Aired}" Width="100" MinWidth="100"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <!-- Level 0: series. Expand to reveal its seasons. -->
                                <GroupStyle>
                                    <GroupStyle.ContainerStyle>
                                        <Style TargetType="{x:Type GroupItem}">
                                            <Setter Property="Template">
                                                <Setter.Value>
                                                    <ControlTemplate TargetType="{x:Type GroupItem}">
                                                        <Expander IsExpanded="False" Margin="0,1,0,0">
                                                            <Expander.Header>
                                                                <TextBlock Text="{Binding Name}" FontWeight="Bold"/>
                                                            </Expander.Header>
                                                            <ItemsPresenter/>
                                                        </Expander>
                                                    </ControlTemplate>
                                                </Setter.Value>
                                            </Setter>
                                        </Style>
                                    </GroupStyle.ContainerStyle>
                                </GroupStyle>
                                <!-- Level 1: season. Expand to reveal its episodes. -->
                                <GroupStyle>
                                    <GroupStyle.ContainerStyle>
                                        <Style TargetType="{x:Type GroupItem}">
                                            <Setter Property="Template">
                                                <Setter.Value>
                                                    <ControlTemplate TargetType="{x:Type GroupItem}">
                                                        <Expander IsExpanded="False" Margin="16,1,0,0">
                                                            <Expander.Header>
                                                                <TextBlock Text="{Binding Name}"/>
                                                            </Expander.Header>
                                                            <ItemsPresenter/>
                                                        </Expander>
                                                    </ControlTemplate>
                                                </Setter.Value>
                                            </Setter>
                                        </Style>
                                    </GroupStyle.ContainerStyle>
                                </GroupStyle>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <!-- Tab 2: present files Jellyfin could not assign a season to. -->
            <TabItem x:Name="Tab_Unknown" Header="{{TabUnknownHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabUnknownHint}}"/>
                    <!-- Shown only when the JFLint plugin did not answer and a slower route
                         had to fill this tab. Silence would make a broken plugin look like
                         a merely sluggish tool. -->
                    <TextBlock x:Name="Warn_Unknown" DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="#FFCC7A00"
                               TextWrapping="Wrap" Visibility="Collapsed"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SortLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <ComboBox x:Name="Sort_Unknown" Width="230" DockPanel.Dock="Left">
                            <ComboBox.ItemTemplate>
                                <DataTemplate>
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock FontFamily="Segoe MDL2 Assets" Text="{Binding Icon}" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                        <TextBlock Text="{Binding Label}"/>
                                    </StackPanel>
                                </DataTemplate>
                            </ComboBox.ItemTemplate>
                        </ComboBox>
                        <TextBox x:Name="Filter_Unknown" Margin="8,0,0,0" Padding="4"/>
                    </DockPanel>
                    <!-- The groups of this tab start COLLAPSED, and a DataGrid measures its scroll extent
                         from its ROWS - with none realized it reports ~72 px and hides the horizontal
                         scrollbar, so the right-hand column headers cannot be reached at all, let alone
                         dragged. Measured: extent 72 collapsed against 902 expanded. This wrapper scrolls
                         instead; the grid keeps its own vertical scrolling and its virtualization
                         (measured: 0 of 2000 rows realized while collapsed). -->
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Unknown" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserSortColumns="False" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColEpisode}}" Binding="{Binding EpisodeLabel}" Width="90" MinWidth="90"/>
                                <DataGridTextColumn Header="{{ColTitleName}}" Binding="{Binding Title}" Width="500" MinWidth="250"/>
                                <DataGridTextColumn Header="{{ColFile}}" Binding="{Binding File}" Width="360" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <!-- One level: series. Expand to reveal its unassigned files. -->
                                <GroupStyle>
                                    <GroupStyle.ContainerStyle>
                                        <Style TargetType="{x:Type GroupItem}">
                                            <Setter Property="Template">
                                                <Setter.Value>
                                                    <ControlTemplate TargetType="{x:Type GroupItem}">
                                                        <Expander IsExpanded="False" Margin="0,1,0,0">
                                                            <Expander.Header>
                                                                <TextBlock Text="{Binding Name}" FontWeight="Bold"/>
                                                            </Expander.Header>
                                                            <ItemsPresenter/>
                                                        </Expander>
                                                    </ControlTemplate>
                                                </Setter.Value>
                                            </Setter>
                                        </Style>
                                    </GroupStyle.ContainerStyle>
                                </GroupStyle>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <!-- Tab 3: extras/special-feature videos not attached to any series. -->
            <TabItem x:Name="Tab_Extras" Header="{{TabExtrasHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabExtrasHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SortLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <ComboBox x:Name="Sort_Extras" Width="230" DockPanel.Dock="Left">
                            <ComboBox.ItemTemplate>
                                <DataTemplate>
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock FontFamily="Segoe MDL2 Assets" Text="{Binding Icon}" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                        <TextBlock Text="{Binding Label}"/>
                                    </StackPanel>
                                </DataTemplate>
                            </ComboBox.ItemTemplate>
                        </ComboBox>
                        <TextBox x:Name="Filter_Extras" Margin="8,0,0,0" Padding="4"/>
                    </DockPanel>
                    <!-- The groups of this tab start COLLAPSED, and a DataGrid measures its scroll extent
                         from its ROWS - with none realized it reports ~72 px and hides the horizontal
                         scrollbar, so the right-hand column headers cannot be reached at all, let alone
                         dragged. Measured: extent 72 collapsed against 902 expanded. This wrapper scrolls
                         instead; the grid keeps its own vertical scrolling and its virtualization
                         (measured: 0 of 2000 rows realized while collapsed). -->
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Extras" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserSortColumns="False" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColType}}" Binding="{Binding ExtraType}" Width="110" MinWidth="90"/>
                                <DataGridTextColumn Header="{{ColTitleName}}" Binding="{Binding Title}" Width="500" MinWidth="250"/>
                                <DataGridTextColumn Header="{{ColFile}}" Binding="{Binding File}" Width="360" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <!-- One level: the release folder. Expand to reveal its orphaned extras. -->
                                <GroupStyle>
                                    <GroupStyle.ContainerStyle>
                                        <Style TargetType="{x:Type GroupItem}">
                                            <Setter Property="Template">
                                                <Setter.Value>
                                                    <ControlTemplate TargetType="{x:Type GroupItem}">
                                                        <Expander IsExpanded="False" Margin="0,1,0,0">
                                                            <Expander.Header>
                                                                <TextBlock Text="{Binding Name}" FontWeight="Bold"/>
                                                            </Expander.Header>
                                                            <ItemsPresenter/>
                                                        </Expander>
                                                    </ControlTemplate>
                                                </Setter.Value>
                                            </Setter>
                                        </Style>
                                    </GroupStyle.ContainerStyle>
                                </GroupStyle>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <!-- Tab 4: items whose on-disk folder name doesn't match the recognized name. -->
            <TabItem x:Name="Tab_Mismatch" Header="{{TabMismatchHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabMismatchHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_Mismatch" Padding="4"/>
                    </DockPanel>
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition x:Name="Row_Mismatch_Top" Height="2*" MinHeight="60"/>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition x:Name="Row_Mismatch_Bottom" Height="1*" MinHeight="60"/>
                        </Grid.RowDefinitions>
                        <ScrollViewer Grid.Row="0" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                            <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Mismatch" AutoGenerateColumns="False" IsReadOnly="True"
                                      HeadersVisibility="All" RowHeaderWidth="40" CanUserAddRows="False"
                                      GridLinesVisibility="Horizontal">
                                <DataGrid.ContextMenu>
                                    <ContextMenu>
                                        <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                    </ContextMenu>
                                </DataGrid.ContextMenu>
                                <DataGrid.Columns>
                                    <DataGridTextColumn Header="{{ColOverlap}}" Binding="{Binding Overlap}" SortMemberPath="OverlapVal" Width="70" MinWidth="60"/>
                                    <DataGridTextColumn Header="{{ColType}}" Binding="{Binding Kind}" Width="60" MinWidth="50"/>
                                    <DataGridTextColumn Header="{{ColNameNoUser}}" Binding="{Binding JellyfinName}" Width="300" MinWidth="170"/>
                                    <DataGridTextColumn Header="{{ColNameUser}}" Binding="{Binding JellyfinNameUser}" Width="300" MinWidth="170"/>
                                    <DataGridTextColumn Header="{{ColFolder}}" Binding="{Binding Folder}" Width="400" MinWidth="170"/>
                                </DataGrid.Columns>
                            </DataGrid>
                        </ScrollViewer>
                        <!-- Drag to change how the two lists share the height; the ratio is saved on close. -->
                        <GridSplitter Grid.Row="1" Height="5" HorizontalAlignment="Stretch" VerticalAlignment="Center"
                                      ResizeBehavior="PreviousAndNext" ResizeDirection="Rows" Background="#FFD0D0D0"
                                      ToolTip="{{TabMismatchSplitterTip}}"/>
                        <DockPanel Grid.Row="2">
                            <DockPanel DockPanel.Dock="Top" Margin="0,6,0,4">
                                <Button x:Name="Btn_Mismatch_Ok" DockPanel.Dock="Left" Content="{{TabMismatchBtnMarkOk}}" Padding="8,3" Margin="0,0,8,0"
                                        ToolTip="{{TabMismatchBtnMarkOkTip}}"/>
                                <Button x:Name="Btn_Mismatch_Undo" DockPanel.Dock="Right" Content="{{TabMismatchBtnUndo}}" Padding="8,3" Margin="8,0,0,0"
                                        ToolTip="{{TabMismatchBtnUndoTip}}"/>
                                <TextBlock x:Name="Ok_Label" DockPanel.Dock="Right" Text="{{TabMismatchOkLabel}} (0)" FontWeight="Bold" VerticalAlignment="Center" Margin="8,0,0,0"/>
                                <TextBlock Text="{{TabMismatchReasonLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                <TextBox x:Name="Ok_Reason" Padding="4" ToolTip="{{TabMismatchReasonTip}}"/>
                            </DockPanel>
                            <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                                <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Mismatch_Ok" AutoGenerateColumns="False" IsReadOnly="True"
                                          HeadersVisibility="Column" CanUserAddRows="False"
                                          GridLinesVisibility="Horizontal">
                                    <DataGrid.ContextMenu>
                                        <ContextMenu>
                                            <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                        </ContextMenu>
                                    </DataGrid.ContextMenu>
                                    <!-- Entries whose folder the scan no longer returns: greyed out. -->
                                    <DataGrid.RowStyle>
                                        <Style TargetType="DataGridRow">
                                            <Style.Triggers>
                                                <DataTrigger Binding="{Binding IsMissing}" Value="True">
                                                    <Setter Property="Foreground" Value="Gray"/>
                                                    <Setter Property="FontStyle" Value="Italic"/>
                                                </DataTrigger>
                                            </Style.Triggers>
                                        </Style>
                                    </DataGrid.RowStyle>
                                    <DataGrid.Columns>
                                        <DataGridTextColumn Header="{{ColType}}" Binding="{Binding Kind}" Width="90" MinWidth="70"/>
                                        <DataGridTextColumn Header="{{ColName}}" Binding="{Binding JellyfinName}" Width="280" MinWidth="150"/>
                                        <DataGridTextColumn Header="{{ColFolder}}" Binding="{Binding Folder}" Width="340" MinWidth="150"/>
                                        <DataGridTextColumn Header="{{ColReason}}" Binding="{Binding Reason}" Width="260" MinWidth="150"/>
                                        <DataGridTextColumn Header="{{ColSince}}" Binding="{Binding Added}" Width="90" MinWidth="80"/>
                                    </DataGrid.Columns>
                                </DataGrid>
                            </ScrollViewer>
                        </DockPanel>
                    </Grid>
                </DockPanel>
            </TabItem>
            <!-- Tab 5: items Jellyfin could not identify at all - no provider id whatsoever.
                 The quietest failure of the lot: such an entry has no description, no images
                 and no episode titles, and nothing else in this tool flags it. -->
            <TabItem x:Name="Tab_NoId" Header="{{TabNoIdHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabNoIdHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_NoId" Padding="4"/>
                    </DockPanel>
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_NoId" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColType}}" Binding="{Binding Kind}" Width="60" MinWidth="50"/>
                                <DataGridTextColumn Header="{{ColName}}" Binding="{Binding JellyfinName}" Width="380" MinWidth="200"/>
                                <DataGridTextColumn Header="{{ColFolder}}" Binding="{Binding Folder}" Width="620" MinWidth="200"/>
                            </DataGrid.Columns>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <!-- Tab 6: folders that exist on the disks but no library covers. Two levels:
                 a base folder directly under a share root (…\J$\Docus) and, where a base
                 folder IS partly covered, its quality sub-folders (…\Anime Movies\720p).
                 Anything Jellyfin never looks at is invisible everywhere else in this tool. -->
            <TabItem x:Name="Tab_Orphan" Header="{{TabOrphanHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabOrphanHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_Orphan" Padding="4"/>
                    </DockPanel>
                    <!-- IsVirtualizingWhenGrouping, same as the grids above: WPF turns UI
                         virtualization OFF for a grouped ItemsControl, and then every column
                         drag re-measures every realized row. Measured at 348 rows: 148 ms per
                         drag step against 9 ms - a factor of 16, and it feels exactly that
                         sluggish. Cheap to miss here because this tab usually holds 4 rows. -->
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Orphan" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColLevel}}" Binding="{Binding Level}" Width="130" MinWidth="80"/>
                                <DataGridTextColumn Header="{{ColDrive}}" Binding="{Binding Drive}" Width="150" MinWidth="90"/>
                                <!-- Both paths, because neither replaces the other: the Windows one
                                     is what Explorer opens, the Jellyfin one is the string that
                                     stands in the library settings and is the only one findable
                                     there. -->
                                <DataGridTextColumn Header="{{ColFolder}}" Binding="{Binding Folder}" Width="360" MinWidth="180"/>
                                <DataGridTextColumn Header="{{ColJellyfinPath}}" Binding="{Binding JellyfinFolder}" Width="420" MinWidth="180"/>
                                <DataGridTextColumn Header="{{ColSubFolders}}" Binding="{Binding SubFolders}" Width="80" MinWidth="60"/>
                                <DataGridTextColumn Header="{{ColVideos}}" Binding="{Binding Videos}" Width="80" MinWidth="60"/>
                            </DataGrid.Columns>
                            <!-- Two directions of the same fault, so one grid with two groups
                                 rather than two grids: folders Jellyfin cannot see, and library
                                 paths that no longer exist. Expanded by default - both lists are
                                 short by nature, and a collapsed group hides the very thing the
                                 tab exists to show. -->
                            <DataGrid.GroupStyle>
                                <GroupStyle>
                                    <GroupStyle.ContainerStyle>
                                        <Style TargetType="{x:Type GroupItem}">
                                            <Setter Property="Template">
                                                <Setter.Value>
                                                    <ControlTemplate TargetType="{x:Type GroupItem}">
                                                        <Expander IsExpanded="True" Margin="0,1,0,0">
                                                            <!-- The count is part of the group NAME, not an ItemCount
                                                                 binding: an empty category carries one placeholder row
                                                                 so its header shows at all, and ItemCount would then
                                                                 read (1) where the truth is (0). -->
                                                            <Expander.Header>
                                                                <TextBlock Text="{Binding Name}" FontWeight="Bold"/>
                                                            </Expander.Header>
                                                            <ItemsPresenter/>
                                                        </Expander>
                                                    </ControlTemplate>
                                                </Setter.Value>
                                            </Setter>
                                        </Style>
                                    </GroupStyle.ContainerStyle>
                                </GroupStyle>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <!-- The next three tabs all come from ONE scan: the same Series/Season/Episode
                 lists answer all of them, so fetching once and splitting the rows here is
                 the difference between one pass over the library and three. They are
                 separate TABS because the three faults have nothing to do with each other
                 once you want to fix them.

                 Same three columns and the same grouped grid every time. What changes is
                 only what goes into Group: the series for the first two, the kind of dead
                 end for the third. -->
            <TabItem x:Name="Tab_Layout" Header="{{TabLayoutHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabLayoutHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_Layout" Padding="4"/>
                    </DockPanel>
                    <!-- IsVirtualizingWhenGrouping: WPF turns UI virtualization OFF as soon
                         as an ItemsControl is grouped, and this grid holds 332 rows. Without
                         it a column drag costs 148 ms per step instead of 9 ms. -->
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Layout" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <!-- Fixed pixel widths, only the LAST column is star. Several star
                                     columns fight back while being dragged: every pixel taken from
                                     one is redistributed over the others, so the grip feels like
                                     rubber. With one star column a drag simply works. -->
                                <DataGridTextColumn Header="{{ColSeries}}" Binding="{Binding Series}" Width="300" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColFinding}}" Binding="{Binding Finding}" Width="330" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColPath}}" Binding="{Binding JellyfinFolder}" Width="500" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <GroupStyle ContainerStyle="{StaticResource GroupExpander}"/>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <TabItem x:Name="Tab_DupSeason" Header="{{TabDupSeasonHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabDupSeasonHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_DupSeason" Padding="4"/>
                    </DockPanel>
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_DupSeason" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColSeries}}" Binding="{Binding Series}" Width="300" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColFinding}}" Binding="{Binding Finding}" SortMemberPath="SortKey" Width="330" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColPath}}" Binding="{Binding JellyfinFolder}" Width="500" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <GroupStyle ContainerStyle="{StaticResource GroupExpander}"/>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <TabItem x:Name="Tab_DupEpisode" Header="{{TabDupEpisodeHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabDupEpisodeHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_DupEpisode" Padding="4"/>
                    </DockPanel>
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_DupEpisode" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.RowStyle>
                                <!-- One series group holds many episode numbers, so the shade
                                     alternates per NUMBER: the copies of one episode share a
                                     background and what belongs together is visible without
                                     reading it. Row-by-row zebra striping would say the
                                     opposite. The movie tab deliberately has none - a group
                                     there is already exactly one identity. -->
                                <Style TargetType="DataGridRow">
                                    <Style.Triggers>
                                        <DataTrigger Binding="{Binding Shade}" Value="True">
                                            <Setter Property="Background" Value="#14000000"/>
                                        </DataTrigger>
                                    </Style.Triggers>
                                </Style>
                            </DataGrid.RowStyle>
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColSeries}}" Binding="{Binding Series}" Width="300" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColFinding}}" Binding="{Binding Finding}" SortMemberPath="SortKey" Width="330" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColPath}}" Binding="{Binding JellyfinFolder}" Width="500" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <GroupStyle ContainerStyle="{StaticResource GroupExpander}"/>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <TabItem x:Name="Tab_DupMovie" Header="{{TabDupMovieHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabDupMovieHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_DupMovie" Padding="4"/>
                    </DockPanel>
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <!-- No row shading here, unlike the episode tab: there a series group
                             holds several episode numbers and the shading is what pairs the
                             copies. A movie group IS one identity, so every row in it already
                             belongs together and the stripe would only add noise. -->
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_DupMovie" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColSeries}}" Binding="{Binding Series}" Width="300" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColFinding}}" Binding="{Binding Finding}" SortMemberPath="SortKey" Width="330" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColPath}}" Binding="{Binding JellyfinFolder}" Width="500" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <GroupStyle ContainerStyle="{StaticResource GroupExpander}"/>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <TabItem x:Name="Tab_DeadEnd" Header="{{TabDeadEndHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabDeadEndHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_DeadEnd" Padding="4"/>
                    </DockPanel>
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_DeadEnd" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <!-- Copy stays FIRST: the shared loop wires Items[0]. -->
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                    <Separator/>
                                    <!-- Acts on the orphan rows only; the other two groups of
                                         this tab are healthy folders that were read badly. -->
                                    <MenuItem x:Name="Ctx_DeadEnd_Remove" Header="{{CtxRemoveOrphan}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColSeries}}" Binding="{Binding Series}" Width="300" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColFinding}}" Binding="{Binding Finding}" SortMemberPath="SortKey" Width="330" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColPath}}" Binding="{Binding JellyfinFolder}" Width="500" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <GroupStyle ContainerStyle="{StaticResource GroupExpander}"/>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <!-- Reads the DISK rather than the API, like Tab_Subs and Tab_Stale. -->
            <TabItem x:Name="Tab_Subs" Header="{{TabSubsHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabSubsHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <!-- Both checks walk every library root over SMB and cost about two
                             minutes, so they are NOT part of the automatic refresh - they sit
                             behind this button. -->
                        <Button x:Name="Btn_Scan_Folders" DockPanel.Dock="Right" Margin="8,0,0,0" Padding="8,2"
                                Content="{{TabSubsScan}}" ToolTip="{{TabSubsScanTip}}"/>
                        <TextBox x:Name="Filter_Subs" Padding="4"/>
                    </DockPanel>
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Subs" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColSeries}}" Binding="{Binding Series}" Width="300" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColFinding}}" Binding="{Binding Finding}" SortMemberPath="SortKey" Width="330" MinWidth="120"/>
                                <!-- Neutral header: the rows of this tab carry a WINDOWS path,
                                     because the checks behind them read the disk directly. -->
                                <DataGridTextColumn Header="{{ColPath}}" Binding="{Binding JellyfinFolder}" Width="500" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <GroupStyle ContainerStyle="{StaticResource GroupExpander}"/>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <!-- Compares the library against the DISK the other way round from Tab_Orphan:
                 that one finds folders Jellyfin cannot see, this one finds paths Jellyfin
                 still believes in. Cheap enough to load by itself - see the scan. -->
            <TabItem x:Name="Tab_Stale" Header="{{TabStaleHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabStaleHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="Filter_Stale" Padding="4"/>
                    </DockPanel>
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Stale" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <!-- Copy stays FIRST: the shared loop over the findings
                                         tabs wires Items[0] as the diagnosis entry. -->
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                    <Separator/>
                                    <MenuItem x:Name="Ctx_Stale_Remove" Header="{{CtxRemoveFromJf}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="{{ColSeries}}" Binding="{Binding Series}" Width="300" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColFinding}}" Binding="{Binding Finding}" SortMemberPath="SortKey" Width="330" MinWidth="120"/>
                                <!-- The JELLYFIN path on purpose: it is what stands in the
                                     database and what the diagnosis translates back. -->
                                <DataGridTextColumn Header="{{ColPath}}" Binding="{Binding JellyfinFolder}" Width="500" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <GroupStyle ContainerStyle="{StaticResource GroupExpander}"/>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <!-- The server's own log, not the API. Behind a button: 7 days is ~30 MB over
                 HTTP, and a log is something you go and look at, not something you want
                 fetched on every start. -->
            <TabItem x:Name="Tab_Log" Header="{{TabLogHeader}}">
                <DockPanel Margin="4">
                    <TextBlock DockPanel.Dock="Top" Margin="2,0,2,6" Foreground="Gray" TextWrapping="Wrap"
                               Text="{{TabLogHint}}"/>
                    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                        <TextBlock Text="{{SearchLabel}}" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <Button x:Name="Btn_Scan_Log" DockPanel.Dock="Right" Margin="8,0,0,0" Padding="8,2"
                                Content="{{TabLogScan}}" ToolTip="{{TabLogScanTip}}"/>
                        <TextBox x:Name="Filter_Log" Padding="4"/>
                    </DockPanel>
                    <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                        <DataGrid ScrollViewer.HorizontalScrollBarVisibility="Disabled" x:Name="Grid_Log" AutoGenerateColumns="False" IsReadOnly="True"
                                  HeadersVisibility="Column" CanUserAddRows="False"
                                  VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Standard"
                                  GridLinesVisibility="Horizontal">
                            <DataGrid.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Header="{{CtxCopyDiag}}" InputGestureText="{{CtxCopyDiagGesture}}"/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                            <DataGrid.Columns>
                                <!-- Same row shape as every other findings tab, only the two
                                     headers differ: a log line has a time, not a series. -->
                                <DataGridTextColumn Header="{{ColWhen}}" Binding="{Binding Series}" SortMemberPath="SortKey" Width="190" MinWidth="120"/>
                                <DataGridTextColumn Header="{{ColMessage}}" Binding="{Binding Finding}" Width="620" MinWidth="200"/>
                                <DataGridTextColumn Header="{{ColPath}}" Binding="{Binding JellyfinFolder}" Width="420" MinWidth="200"/>
                            </DataGrid.Columns>
                            <DataGrid.GroupStyle>
                                <GroupStyle ContainerStyle="{StaticResource GroupExpander}"/>
                            </DataGrid.GroupStyle>
                        </DataGrid>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
        </TabControl>
        <!-- Warning banner shown (top-right, over the empty part of the tab strip) while
             a Jellyfin library scan runs, because the numbers can be incomplete then. -->
        <TextBlock x:Name="Warn_Scan" Text="{{WarnScan}}" Visibility="Collapsed"
                   HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,5,12,0"
                   Foreground="#FFCC7A00" FontWeight="Bold"
                   ToolTip="{{WarnScanTip}}"/>
        </Grid>
    </DockPanel>
</Window>
'@

        # Fill the placeholders. The values are XML-escaped: an & or < in a translation
        # would otherwise break the XAML. A key with no translation is left standing as
        # its own name, so a gap in the language file is obvious at a glance.
        $xamlText = [regex]::Replace($xamlText, '\{\{(\w+)\}\}', {
            param($m)
            $k = $m.Groups[1].Value
            $v = if ($Lang -and $Lang.ContainsKey($k)) { [string]$Lang[$k] } else { $k }
            [System.Security.SecurityElement]::Escape($v)
        })
        [xml]$xaml = $xamlText

        $window = [System.Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($xaml))
        $window.Title = $Title
        # Window icon (taskbar + title bar), if an icon file was supplied and exists.
        if ($IconPath -and (Test-Path -LiteralPath $IconPath -PathType Leaf)) {
            try { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([uri]::new($IconPath)) } catch { }
        }
        # ---- The tabs, one entry per tab ----
        # Everything a tab owns, keyed by the SAME names the scan table uses further down.
        # Nothing here is named after a position - not the x:Names, not the language keys,
        # not the state-file keys - so a tab can move without touching any of it.
        #
        # The point of the table is the generic loops below: they iterate IT instead of a
        # hand-written list of grids. Such a list silently skips whatever is added next, which
        # is how the Setup tab ended up without ellipsis, without a zoomed context menu and
        # without restored column widths, three separate times.
        #
        # Roles ending in "Name" hold an x:Name and are resolved below; everything else is
        # plain metadata. LabelKey is the language key of the header, Auto says whether the
        # tab fills itself at start-up (Subs does not - its data comes off the disk and takes
        # two minutes, so it waits for the button).
        $script:tab_ui = [ordered]@{
            Missing   = @{ TabName = 'Tab_Missing';   GridName = 'Grid_Missing';   FilterName = 'Filter_Missing';   LabelKey = 'TabMissingHeader';   Auto = $true }
            Unknown   = @{ TabName = 'Tab_Unknown';   GridName = 'Grid_Unknown';   FilterName = 'Filter_Unknown';   LabelKey = 'TabUnknownHeader';   Auto = $true; SortName = 'Sort_Unknown'; WarnName = 'Warn_Unknown' }
            Extras    = @{ TabName = 'Tab_Extras';    GridName = 'Grid_Extras';    FilterName = 'Filter_Extras';    LabelKey = 'TabExtrasHeader';    Auto = $true; SortName = 'Sort_Extras' }
            Mismatch  = @{ TabName = 'Tab_Mismatch';  GridName = 'Grid_Mismatch';  FilterName = 'Filter_Mismatch';  LabelKey = 'TabMismatchHeader';  Auto = $true; GridOkName = 'Grid_Mismatch_Ok' }
            NoId      = @{ TabName = 'Tab_NoId';      GridName = 'Grid_NoId';      FilterName = 'Filter_NoId';      LabelKey = 'TabNoIdHeader';      Auto = $true }
            Orphan    = @{ TabName = 'Tab_Orphan';    GridName = 'Grid_Orphan';    FilterName = 'Filter_Orphan';    LabelKey = 'TabOrphanHeader';    Auto = $true }
            Layout    = @{ TabName = 'Tab_Layout';    GridName = 'Grid_Layout';    FilterName = 'Filter_Layout';    LabelKey = 'TabLayoutHeader';    Auto = $true }
            DupSeason = @{ TabName = 'Tab_DupSeason'; GridName = 'Grid_DupSeason'; FilterName = 'Filter_DupSeason'; LabelKey = 'TabDupSeasonHeader'; Auto = $true }
            DupEpisode = @{ TabName = 'Tab_DupEpisode'; GridName = 'Grid_DupEpisode'; FilterName = 'Filter_DupEpisode'; LabelKey = 'TabDupEpisodeHeader'; Auto = $true }
            DupMovie  = @{ TabName = 'Tab_DupMovie';  GridName = 'Grid_DupMovie';  FilterName = 'Filter_DupMovie';  LabelKey = 'TabDupMovieHeader';  Auto = $true }
            DeadEnd   = @{ TabName = 'Tab_DeadEnd';   GridName = 'Grid_DeadEnd';   FilterName = 'Filter_DeadEnd';   LabelKey = 'TabDeadEndHeader';   Auto = $true }
            Subs      = @{ TabName = 'Tab_Subs';      GridName = 'Grid_Subs';      FilterName = 'Filter_Subs';      LabelKey = 'TabSubsHeader';      Auto = $false }
            Stale     = @{ TabName = 'Tab_Stale';     GridName = 'Grid_Stale';     FilterName = 'Filter_Stale';     LabelKey = 'TabStaleHeader';     Auto = $true }
            Log       = @{ TabName = 'Tab_Log';       GridName = 'Grid_Log';       FilterName = 'Filter_Log';       LabelKey = 'TabLogHeader';       Auto = $false }
        }
        # Resolve every x:Name once. A typo here is a hard stop rather than a $null that only
        # shows up as a dead button much later. Only the *Name roles are x:Names - without
        # that filter the loop would hand FindName a language key and throw on a table that
        # is perfectly correct.
        foreach ($k in $script:tab_ui.Keys)
        {
            $e = $script:tab_ui[$k]
            foreach ($role in @($e.Keys | Where-Object { $_ -like '*Name' }))
            {
                $el = $window.FindName($e[$role])
                if (-not $el) { throw "XAML element '$($e[$role])' for tab '$k' not found" }
                $e[($role -replace 'Name$', '')] = $el
            }
            if (-not $Lang.ContainsKey($e.LabelKey)) { throw "language key '$($e.LabelKey)' for tab '$k' not found" }
        }
        # Speaking aliases, because $grid_layout reads better than
        # $script:tab_ui['Layout'].Grid at each of the ~300 places below.
        $grid_missing    = $script:tab_ui['Missing'].Grid
        $filter_missing  = $script:tab_ui['Missing'].Filter
        $grid_unknown    = $script:tab_ui['Unknown'].Grid
        $filter_unknown  = $script:tab_ui['Unknown'].Filter
        $sort_unknown    = $script:tab_ui['Unknown'].Sort
        $warn_unknown    = $script:tab_ui['Unknown'].Warn
        $grid_extras     = $script:tab_ui['Extras'].Grid
        $filter_extras   = $script:tab_ui['Extras'].Filter
        $sort_extras     = $script:tab_ui['Extras'].Sort
        $grid_mismatch   = $script:tab_ui['Mismatch'].Grid
        $filter_mismatch = $script:tab_ui['Mismatch'].Filter
        $grid_mismatch_ok = $script:tab_ui['Mismatch'].GridOk
        $grid_noid       = $script:tab_ui['NoId'].Grid
        $filter_noid     = $script:tab_ui['NoId'].Filter
        $grid_orphan     = $script:tab_ui['Orphan'].Grid
        $filter_orphan   = $script:tab_ui['Orphan'].Filter
        $grid_layout     = $script:tab_ui['Layout'].Grid
        $filter_layout   = $script:tab_ui['Layout'].Filter
        $grid_dupseason  = $script:tab_ui['DupSeason'].Grid
        $filter_dupseason = $script:tab_ui['DupSeason'].Filter
        $grid_dupepisode = $script:tab_ui['DupEpisode'].Grid
        $filter_dupepisode = $script:tab_ui['DupEpisode'].Filter
        $grid_dupmovie   = $script:tab_ui['DupMovie'].Grid
        $filter_dupmovie = $script:tab_ui['DupMovie'].Filter
        $grid_deadend    = $script:tab_ui['DeadEnd'].Grid
        $filter_deadend  = $script:tab_ui['DeadEnd'].Filter
        $grid_subs       = $script:tab_ui['Subs'].Grid
        $filter_subs     = $script:tab_ui['Subs'].Filter
        $grid_stale      = $script:tab_ui['Stale'].Grid
        $filter_stale    = $script:tab_ui['Stale'].Filter
        $grid_log        = $script:tab_ui['Log'].Grid
        $filter_log      = $script:tab_ui['Log'].Filter
        # The order the tab headers appear in. THIS is the only place it is written down:
        # WPF lays them out in the order of TabControl.Items, and that collection can be
        # reordered at runtime (verified: headers A,B,C become C,A,B, FindName still
        # resolves, content and selection survive). TabIndex does NOT do it - that only
        # steers the Tab key.
        # Stale sits next to Orphan on purpose: they are the SAME comparison in opposite
        # directions - folder on disk the library does not know, against library path that
        # is no longer on disk. Log goes last, it is the only tab not about the library.
        # The three "held twice" tabs sit together: same question, three scopes - a season
        # number twice in one series, an episode number covered by two files, a movie
        # identity carried by several files.
        $script:tab_order = @('Missing', 'Unknown', 'Extras', 'Mismatch', 'NoId', 'Orphan', 'Stale',
                              'Layout', 'DupSeason', 'DupEpisode', 'DupMovie', 'DeadEnd', 'Subs', 'Log')

        # Name-and-grid pairs, for the column widths in the state file.
        $script:grids_by_name = @(foreach ($e in $script:tab_ui.Values) {
            , @($e.GridName, $e.Grid)
            if ($e.Contains('GridOk')) { , @($e.GridOkName, $e.GridOk) }
        })
        # Put the headers in the order $script:tab_order asks for. Removing and re-adding a
        # TabItem keeps its x:Name, its content and its handlers - only the position moves.
        # A key missing from the order list would silently drop its tab, so that is a throw.
        $tabs = $window.FindName('Tabs')
        $missingKeys = @($script:tab_ui.Keys | Where-Object { $_ -notin $script:tab_order })
        if ($missingKeys.Count) { throw "tabOrder is missing: $($missingKeys -join ', ')" }
        $orderedTabs = @($script:tab_order | ForEach-Object { $script:tab_ui[$_].Tab })
        foreach ($it in $orderedTabs) { $tabs.Items.Remove($it) }
        foreach ($it in $orderedTabs) { $null = $tabs.Items.Add($it) }
        $tabs.SelectedIndex = 0

        # Every grid there is, in the order the tabs are shown - the one list the generic
        # loops use, so nothing added later can be forgotten in one of them.
        $script:all_grids = @(foreach ($k in $script:tab_order) {
            $e = $script:tab_ui[$k]
            $e.Grid
            if ($e.Contains('GridOk')) { $e.GridOk }
        })

        # Ellipsis + tooltip for every text column of every grid. Done here rather than
        # per column in the XAML: 28 columns across 8 grids would be 28 identical
        # attributes to keep in step, and a column added later would silently miss out.
        $cell_text_style = $window.FindResource('CellText')
        foreach ($g in $script:all_grids)
        {
            foreach ($col in $g.Columns)
            {
                if ($col -is [System.Windows.Controls.DataGridTextColumn]) { $col.ElementStyle = $cell_text_style }
            }
        }

        $ok_reason    = $window.FindName('Ok_Reason')
        $ok_label     = $window.FindName('Ok_Label')
        $btn_mismatch_ok     = $window.FindName('Btn_Mismatch_Ok')
        $btn_mismatch_undo   = $window.FindName('Btn_Mismatch_Undo')
        $row_mismatch_top     = $window.FindName('Row_Mismatch_Top')
        $row_mismatch_bottom  = $window.FindName('Row_Mismatch_Bottom')
        # Resolved with everything else in $script:tab_ui above; named here for readability.
        $tab_missing   = $script:tab_ui['Missing'].Tab
        $tab_unknown   = $script:tab_ui['Unknown'].Tab
        $tab_extras    = $script:tab_ui['Extras'].Tab
        $tab_mismatch  = $script:tab_ui['Mismatch'].Tab
        $tab_noid      = $script:tab_ui['NoId'].Tab
        $tab_orphan    = $script:tab_ui['Orphan'].Tab
        $tab_layout    = $script:tab_ui['Layout'].Tab
        $tab_dupseason = $script:tab_ui['DupSeason'].Tab
        $tab_deadend   = $script:tab_ui['DeadEnd'].Tab
        $tab_subs      = $script:tab_ui['Subs'].Tab
        $warn_scan    = $window.FindName('Warn_Scan')
        # Tab headers carry the counts so you see the size of each list at a glance. Driven
        # off the table rather than written out per tab: this was ten near-identical lines,
        # and the eleventh tab is exactly the one that would have been forgotten. A tab that
        # does not scan at start-up gets no "(loading…)" - it is not loading, it is waiting
        # for its button, and saying otherwise reads like a hang.
        foreach ($e in $script:tab_ui.Values)
        {
            $e.Tab.Header = if ($e.Auto) { '{0} ({1})' -f $Lang[$e.LabelKey], $Lang.Loading } else { [string]$Lang[$e.LabelKey] }
        }
        # The window title repeats all five tab headers, so the taskbar entry alone says
        # how much is open in each list - without switching tabs or even focusing the
        # window. Built from the headers themselves, so it follows them automatically,
        # loading states included. Called wherever a header changes.
        $update_title = { $window.Title = '{0} - {1}' -f $Title, ((@($tabs.Items | ForEach-Object { $_.Header })) -join ', ') }
        & $update_title
        # The collection views are created once the matching background scan returns;
        # the sort and filter handlers below guard on them being $null until then.
        $view_unknown = $null
        $view_extras = $null
        $view_mismatch = $null
        $view_noid = $null
        $view_orphan = $null
        $script:view_layout    = $null
        $script:view_dupseason = $null
        $script:view_deadend   = $null
        $script:view_subs      = $null
        $script:view_stale     = $null
        $script:view_log       = $null
        # Size of the "Remove from Jellyfin" window, remembered across runs. It is a second
        # Window and has no state of its own. Declared HERE, before the state file is read a
        # few lines below - declaring it further down (next to the removal code) meant the
        # loaded values were overwritten with zeros immediately afterwards, and the size was
        # never restored. 0 means "nothing stored yet"; then the XAML default applies.
        $script:remove_win = @{ W = 0.0; H = 0.0 }
        $filter_missing = $window.FindName('Filter_Missing')
        $sort   = $window.FindName('Sort')
        $status = $window.FindName('Status')
        $btn_refresh    = $window.FindName('Btn_Refresh')
        $btn_refresh_tab = $window.FindName('Btn_Refresh_Tab')
        $btn_open_folder = $window.FindName('Btn_Open_Folder')
        $btn_copy_folder = $window.FindName('Btn_Copy_Folder')
        $btn_open_url    = $window.FindName('Btn_Open_Url')
        $btn_copy_url    = $window.FindName('Btn_Copy_Url')
        $btn_everything_series   = $window.FindName('Btn_Everything_Series')
        $btn_everything_season   = $window.FindName('Btn_Everything_Season')
        $btn_scan_folders = $window.FindName('Btn_Scan_Folders')
        $btn_scan_log     = $window.FindName('Btn_Scan_Log')
        $zoom          = $window.FindName('Zoom')
        $zoom_label     = $window.FindName('Zoom_Label')

        # Sort options with a Segoe MDL2 glyph each (updown = A-Z, up = ascending/few
        # first, down = descending/many first). Order defines the SelectedIndex the
        # sort switch below keys off; index 1 (few missing first) is the default.
        $sort.ItemsSource = @(
            [WpfSortOption]@{ Icon = [string][char]0xE8CB; Label = $Lang.SortSeriesAz }
            [WpfSortOption]@{ Icon = [string][char]0xE70E; Label = $Lang.SortMissingFew }
            [WpfSortOption]@{ Icon = [string][char]0xE70D; Label = $Lang.SortMissingMany }
            [WpfSortOption]@{ Icon = [string][char]0xE70E; Label = $Lang.SortTotalFew }
            [WpfSortOption]@{ Icon = [string][char]0xE70D; Label = $Lang.SortTotalMany }
        )
        $sort.SelectedIndex = 1

        # Reflect the current zoom in the top-right label.
        function Update-ZoomLabel { $zoom_label.Text = '{0} %' -f [int][Math]::Round($zoom.ScaleX * 100) }

        # Anything hosted in its OWN popup window - a ContextMenu, a ToolTip - is not a
        # visual child of the DockPanel that carries the zoom transform, so it stays at
        # 100 % however far the window is zoomed. Measured for a tooltip at 140 %:
        # 282x26 px on screen either way, against 394x36 once the transform reaches it.
        #
        # Both get the window's OWN ScaleTransform rather than a copy each. A Transform may
        # have several parents, and since a popup is no child of the zoomed panel nothing
        # is scaled twice (verified: 1.4x, not 1.96x). That is why Set-Zoom below only has
        # to touch one object.
        foreach ($g in $script:all_grids)
        {
            if ($g.ContextMenu) { $g.ContextMenu.LayoutTransform = $zoom }
        }
        # Every tooltip, through a class handler - and NOT through an implicit Style, which
        # is what stood here and which crashes. A Style FREEZES its setter values when it is
        # sealed, and it is sealed the first time it is applied: the first tooltip shown
        # turned this shared ScaleTransform read-only, and the next zoom died with "Cannot
        # set a property on object 'System.Windows.Media.ScaleTransform' because it is in a
        # read-only state". Measured in isolation - unfrozen in the Setter, frozen the moment
        # the Style is sealed - after the C# port crashed on exactly this.
        #
        # Assigning the property directly freezes nothing, and one class handler still covers
        # every tooltip there will ever be.
        [System.Windows.EventManager]::RegisterClassHandler(
            [System.Windows.Controls.ToolTip],
            [System.Windows.Controls.ToolTip]::OpenedEvent,
            [System.Windows.RoutedEventHandler]{ param($s, $e) $s.LayoutTransform = $zoom })

        # The single place that changes the zoom - window, popups and label together.
        function Set-Zoom([double]$factor)
        {
            $zoom.ScaleX = $factor
            $zoom.ScaleY = $factor
            Update-ZoomLabel
        }

        # Column widths read from the state file, keyed by the grid's x:Name, plus the
        # "already re-applied" marker per grid. Filled by the restore block below.
        $script:stored_widths = @{}
        $script:widths_done   = @{}
        # A stored width is a plain pixel count as text: "190". Parsed back into a
        # DataGridLength here, or $null when the text is unusable.
        #
        # **There are no star columns any more.** A star column could not be dragged
        # predictably - dragging one changed its NEIGHBOUR's factor - and its size lived only
        # in ActualWidth, so a drag on it was never remembered. Every column is a fixed
        # width now and you scroll sideways instead. A "*" or "1.192*" in the file can
        # therefore only come from an older version: rejected, so the XAML width stands and
        # the entry is overwritten with a real number on the next close.
        #
        # Parsed INVARIANT, always. The file has to mean the same thing on any machine, and
        # this is the direction that bites: under de-DE [double]'1.192' is 1192.
        $parse_width = {
            param([string]$text)
            if ([string]::IsNullOrWhiteSpace($text)) { return $null }
            $text = $text.Trim()
            if ($text.EndsWith('*')) { return $null }
            $pixels = 0.0
            if (-not [double]::TryParse($text, [System.Globalization.NumberStyles]::Float,
                                        [System.Globalization.CultureInfo]::InvariantCulture, [ref]$pixels)) { return $null }
            return [System.Windows.Controls.DataGridLength]::new($pixels)
        }
        # A stored width below the column's own MinWidth can only be stale or bogus - WPF
        # cannot produce one by dragging. Applying it would peg the column at MinWidth while
        # the too-small value gets saved back on every close, so the column never recovers.
        $width_usable = {
            param($len, $c)
            if ($null -eq $len) { return $false }
            ([double]$len.Value -ge 20) -and ([double]$len.Value -ge $c.MinWidth)
        }

        # Restore the last window position, size and zoom level (saved on close below).
        # Set before ShowDialog so it overrides the XAML defaults. Bad/partial files are
        # ignored - the defaults simply stand. Off-screen positions are discarded so the
        # window can never open where it cannot be reached (e.g. a detached monitor).
        if ($StatePath -and (Test-Path -LiteralPath $StatePath -PathType Leaf))
        {
        # A companion file that cannot be read STOPS the tool. Carrying on with the defaults
        # would be worse than not starting: closing the window writes those defaults straight
        # over the file, so a damaged one that could still be repaired by hand would be gone.
        # Stopping leaves it untouched and says what to do.
        $fail_unreadable_file = {
            param([string]$path, [string]$what, [string]$reason)
            throw ("{0} could not be read: {1}`n{2}`nFix or delete the file, then start again. Nothing was written." -f $what, $path, $reason)
        }

            # Read one key, or $null if the file does not have it. Necessary because under
            # StrictMode reading an absent property THROWS, and the single catch below would
            # then discard the whole restore - window size, zoom, splitter and every column
            # width - over one missing key. Measured after a key was renamed: the file came
            # back holding nothing but defaults, and nothing said why.
            $state_value = {
                param($o, $name)
                if ($o -and $o.PSObject.Properties[$name]) { $o.PSObject.Properties[$name].Value } else { $null }
            }
            try
            {
                # -ErrorAction Stop, and it matters: this runspace does NOT have
                # $ErrorActionPreference = 'Stop', so a broken file would otherwise leave a
                # non-terminating error behind, $st as $null, and every read below silently
                # returning nothing - the catch would never fire and nobody would learn why
                # the window forgot its size.
                $st = Get-Content -LiteralPath $StatePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                if ($null -eq $st) { throw 'the file parsed to nothing' }
                $sWidth  = & $state_value $st 'Width'
                $sHeight = & $state_value $st 'Height'
                $sLeft   = & $state_value $st 'Left'
                $sTop    = & $state_value $st 'Top'
                $sZoom   = & $state_value $st 'Zoom'
                $sMax    = & $state_value $st 'Maximized'
                $sSplitTop    = & $state_value $st 'Split_Mismatch_Top'
                $sSplitBottom = & $state_value $st 'Split_Mismatch_Bottom'
                $sColumns     = & $state_value $st 'Columns'
                if ($sWidth  -gt 0) { $window.Width  = [double]$sWidth }
                if ($sHeight -gt 0) { $window.Height = [double]$sHeight }
                # Read defensively: a state file written by an older version has neither key,
                # and under StrictMode a plain $st.Remove_Width would throw.
                if ($st.PSObject.Properties['Remove_Width'])  { $script:remove_win.W = [double]$st.Remove_Width }
                if ($st.PSObject.Properties['Remove_Height']) { $script:remove_win.H = [double]$st.Remove_Height }
                if ($null -ne $sLeft -and $null -ne $sTop)
                {
                    $vx = [System.Windows.SystemParameters]::VirtualScreenLeft
                    $vy = [System.Windows.SystemParameters]::VirtualScreenTop
                    $vw = [System.Windows.SystemParameters]::VirtualScreenWidth
                    $vh = [System.Windows.SystemParameters]::VirtualScreenHeight
                    if ([double]$sLeft -ge $vx - 50 -and [double]$sTop -ge $vy - 10 -and
                        [double]$sLeft -le $vx + $vw - 100 -and [double]$sTop -le $vy + $vh - 40)
                    {
                        $window.WindowStartupLocation = 'Manual'
                        $window.Left = [double]$sLeft
                        $window.Top  = [double]$sTop
                    }
                }
                if ($sZoom -ge 0.5 -and $sZoom -le 3.0) { Set-Zoom ([double]$sZoom) }
                if ($sMax) { $window.WindowState = 'Maximized' }
                # Tab 4's splitter position, stored as the two star weights so the ratio
                # survives a different window height.
                if ($sSplitTop -gt 0 -and $sSplitBottom -gt 0)
                {
                    $row_mismatch_top.Height    = [System.Windows.GridLength]::new([double]$sSplitTop, [System.Windows.GridUnitType]::Star)
                    $row_mismatch_bottom.Height = [System.Windows.GridLength]::new([double]$sSplitBottom, [System.Windows.GridUnitType]::Star)
                }
                # Column widths per grid, keyed by the grid's x:Name and then by the column's
                # BINDING PATH - never by position. A positional list silently shifts onto the
                # wrong columns the moment one is added, removed or reordered: dropping tab 5's
                # "Content" column handed its 90 px to "Folder", whose MinWidth is 200, so that
                # column showed 200, saved 90 straight back and was stuck there for good.
                # Setting Width here is NOT enough: until a grid has laid out real cells, the
                # column keeps showing its MinWidth and the assignment is silently lost (the
                # grouped tabs start with every group collapsed, so no cell exists at all).
                # The resolved widths are therefore also kept for $apply_stored_widths below,
                # which re-applies them the moment the first row is realized.
                if ($sColumns)
                {
                    foreach ($pair in $script:grids_by_name)
                    {
                        $stored = & $state_value $sColumns $pair[0]
                        $cols   = $pair[1].Columns
                        $widths = @(for ($i = 0; $i -lt $cols.Count; $i++)
                        {
                            $colKey = [string]$cols[$i].Binding.Path.Path
                            if ($stored -and $stored.PSObject.Properties[$colKey]) { & $parse_width ([string]$stored.$colKey) } else { $null }
                        })
                        for ($i = 0; $i -lt $cols.Count; $i++)
                        {
                            if (& $width_usable $widths[$i] $cols[$i]) { $cols[$i].Width = $widths[$i] }
                        }
                        $script:stored_widths[$pair[0]] = $widths
                    }
                }
            }
            catch
            {
                # The try is here for ONE case: a state file that cannot be read or parsed.
                # Then the XAML defaults simply stand and the window still opens. It used to
                # swallow every other fault too, which is how a restore that quietly gave up
                # on one renamed key went unnoticed. Set-Status does not exist yet at this
                # point, so this goes straight to the console.
                & $fail_unreadable_file $StatePath 'The window state file' $_.Exception.Message
            }
        }
        Update-ZoomLabel

        # A DataGridColumn only accepts a new Width once the grid has laid out real cells;
        # before that it keeps showing its MinWidth and the assignment is lost. LoadingRow
        # fires exactly when the first row - and with it the cells panel - is created, so the
        # stored widths are re-applied there. Once per grid: a column the user has dragged
        # since must never snap back on the next refresh.
        # No .GetNewClosure() and no captured loop variable here: the grid comes in as the
        # event's sender, and the widths are looked up by its name.
        $apply_stored_widths = {
            param($g)
            if (-not $g -or -not $g.Name -or $script:widths_done[$g.Name]) { return }
            $script:widths_done[$g.Name] = $true
            $widths = @($script:stored_widths[$g.Name])
            for ($i = 0; $i -lt [Math]::Min($widths.Count, $g.Columns.Count); $i++)
            {
                if (& $width_usable $widths[$i] $g.Columns[$i]) { $g.Columns[$i].Width = $widths[$i] }
            }
        }
        foreach ($g in $script:all_grids)
        {
            $g.Add_LoadingRow({ param($s, $e) & $apply_stored_widths $s })
        }

        # Report to the status line AND the console. The console line surfaces even
        # while the window is up (same process stdout), so the toolbar/double-click
        # actions are traceable - which folder/URL is used, or why nothing happens.
        function Set-Status([string]$Key, [object[]]$Fmt)
        {
            $en = if ($LangEn -and $LangEn.ContainsKey($Key)) { [string]$LangEn[$Key] } else { $Key }
            $ui = if ($Lang -and $Lang.ContainsKey($Key)) { [string]$Lang[$Key] } else { $en }
            if ($Fmt) { $en = $en -f $Fmt; $ui = $ui -f $Fmt }
            $status.Text = $ui
            Write-JfLine 'info' $en
        }

        # A coloured console line. Write-Host is no use in here: this whole block runs in a
        # runspace with no host attached, so Write-Host goes to the information stream and
        # nowhere a person can see it. [Console] writes to the process's own stdout, which
        # is the window the tool was started from.
        # ALWAYS English, like every console line - the window gets the translation, a
        # pasted log should read the same for everyone.
        function Write-ConsoleLine([string]$Text, [System.ConsoleColor]$Colour)
        {
            try
            {
                $old = [Console]::ForegroundColor
                [Console]::ForegroundColor = $Colour
                [Console]::WriteLine($Text)
                [Console]::ForegroundColor = $old
            }
            catch
            {
                # No console attached (started with -WindowStyle Hidden, output redirected
                # to a place that has no colour): the text still matters more than the ink.
                try { [Console]::WriteLine($Text) } catch { }
            }
        }

        # Every console line carries a level, so a pasted log can be skimmed and grepped.
        # The tag is padded to a fixed width, which means "[jf-lint warn]" and
        # "[jf-lint err ]" line up under "[jf-lint info]" and a search for "jf-lint warn"
        # finds all of them and nothing else.
        #
        #   info   what the tool did, and what it found          plain
        #   warn   the answer is right, the way there was not    yellow
        #   err    the action did not happen                     red
        #
        # The distinction that matters: a fallback is a WARNING, not an error - the finding
        # is correct, it merely took the slow road. A refused delete is an ERROR, because
        # something the user asked for did not happen. Colour is deliberately NOT set for
        # info: those lines keep the terminal's own colour, the way they always have.
        function Write-JfLine([string]$Level, [string]$Text)
        {
            $line = '[jf-lint {0}] {1}' -f $Level.PadRight(4), $Text
            switch ($Level)
            {
                'warn'  { Write-ConsoleLine $line ([System.ConsoleColor]::Yellow) }
                'err'   { Write-ConsoleLine $line ([System.ConsoleColor]::Red) }
                default { try { [Console]::WriteLine($line) } catch { } }
            }
        }

        # Which stage a check ended up on. BOTH are warnings, not errors: the finding is
        # correct either way, only the road there was longer - stage 2 took the supported
        # slow route, stage 3 computed it here without the plugin. Nothing failed, so
        # nothing is red. A rejected API key is a different matter and throws rather than
        # falling through to here.
        function Write-FallbackLines($Fallbacks)
        {
            foreach ($f in @($Fallbacks))
            {
                $reason = if ($f.Reason) { [string]$f.Reason } else { 'no answer' }
                if ($f.Stage -eq 2) { Write-JfLine 'warn' ($LangEn.WarnRouteLib  -f $f.Kind, $reason) }
                else                { Write-JfLine 'warn' ($LangEn.WarnRouteSlow -f $f.Kind, $reason) }
            }
        }

        # The Jellyfin web link to the row's season, or $null.
        function Get-SeasonUrl($row)
        {
            if ($row -and $row.SeasonId -and $ServerId) { "$ServerUrl/web/#/details?id=$($row.SeasonId)&serverId=$ServerId" }
            else { $null }
        }

        # All present (on-disk) episodes of a series with their file paths - one query,
        # reused to locate a season's folder and to derive the on-disk series name.
        function Get-PresentEpisodes($seriesId)
        {
            if (-not $seriesId) { return @() }
            try
            {
                $uri = "$ServerUrl/Items?ParentId=$seriesId&Recursive=true" +
                       "&IncludeItemTypes=Episode&IsMissing=false&Fields=Path&userId=$UserId"
                return @((Invoke-RestMethod -Uri $uri -Headers $headers -TimeoutSec 30 -ErrorAction Stop).Items)
            }
            catch { Set-Status 'StError' $_.Exception.Message; return @() }
        }

        # Windows folder for a present file path, or $null. ($winFile is a file; the
        # folder is its parent.)
        function ConvertTo-LocalFolder($jellyfinPath)
        {
            $winFile = ConvertTo-LocalPath $jellyfinPath $PathMappings
            if ($winFile) { Split-Path -Path $winFile -Parent } else { $null }
        }

        # Resolve the Windows folder of the row's season, or $null (setting a status
        # message explaining why). Used by the folder buttons and the double-click,
        # which genuinely need a local folder.
        function Resolve-SeasonFolder($row)
        {
            if (-not $row -or -not $row.SeriesId) { Set-Status 'StSelectEpisode'; return $null }
            if (-not $PathMappings -or $PathMappings.Count -eq 0)
            {
                Set-Status 'StNoMappings'
                return $null
            }
            $window.Cursor = [System.Windows.Input.Cursors]::Wait
            try
            {
                $ep = Get-PresentEpisodes $row.SeriesId | Where-Object { $_.ParentIndexNumber -eq $row.Season -and $_.Path } | Select-Object -First 1
                if (-not $ep)
                {
                    Set-Status 'StNoPresentEpisode' $row.Series, $row.Season
                    return $null
                }
                $dir = ConvertTo-LocalFolder $ep.Path
                if (-not $dir) { Set-Status 'StNoMappingMatched' $ep.Path; return $null }
                return $dir
            }
            finally { $window.Cursor = $null }
        }

        function Set-Clipboard-Text($text)
        {
            try { [System.Windows.Clipboard]::SetText($text); return $true }
            catch { Set-Status 'StClipboardError' $_.Exception.Message; return $false }
        }

        # Launching something must never take the window down with it. Under
        # $ErrorActionPreference = 'Stop' a failure throws - no handler registered for a URL,
        # a folder that vanished between Test-Path and here, Everything not installed - and an
        # exception inside a WPF event handler ends the PROCESS. So every launch goes through
        # this one place and a failure lands in the status line, where the other diagnostics
        # are. Deliberately not named $args: that is an automatic variable.
        function Start-Detached([string]$file, [string[]]$arguments)
        {
            try
            {
                if ($arguments) { Start-Process -FilePath $file -ArgumentList $arguments }
                else            { Start-Process -FilePath $file }
                return $true
            }
            catch { Set-Status 'StStartFailed' $_.Exception.Message; return $false }
        }

        # Series name from a release folder name: everything before the first year or
        # season token (e.g. "Mech-X4.S01.German..." -> "Mech-X4",
        # "Moonlight.2007.S01..." -> "Moonlight"). Falls back to the whole name.
        function Get-SeriesSearchTerm($folderLeaf)
        {
            if ($folderLeaf -match '^(.+?)[.\s_-]+((?:19|20)\d{2}|S\d{1,2}(?:E\d+)?)(?=[.\s_-]|$)') { $matches[1] }
            else { $folderLeaf }
        }

        # Open Everything (new window) with the given search term, mirroring the
        # AutoHotkey call: Everything.exe -newwindow -search "<term>". The "frfo:"
        # filter is prepended so Everything scopes the search accordingly.
        function Start-EverythingSearch($term)
        {
            if ([string]::IsNullOrWhiteSpace($EverythingPath)) { Set-Status 'StNoEverythingPath'; return }
            if (-not (Test-Path -LiteralPath $EverythingPath)) { Set-Status 'StEverythingMissing' $EverythingPath; return }
            $query = "frfo:$term"
            Set-Status 'StEverythingSearch' $query
            $null = Start-Detached $EverythingPath @("-newwindow", "-search", $query)
        }

        # On-disk series name for the Everything search: derived from any present
        # episode's release folder (everything before the year/Sxx). Falls back to the
        # Jellyfin series name when the series has no local files (or no mappings).
        function Get-SeriesTerm($row, $present)
        {
            $epAny = $present | Where-Object { $_.Path } | Select-Object -First 1
            if ($epAny)
            {
                $dir = ConvertTo-LocalFolder $epAny.Path
                if ($dir) { return (Get-SeriesSearchTerm (Split-Path $dir -Leaf)) }
            }
            return $row.Series
        }

        # Tab 1's view is built by its background scan just like tabs 2-4, so it does not
        # exist yet; every handler below is guarded until the bind handler creates it.
        $view_missing = $null

        # Reorder only the series groups (per the sort bar), keeping seasons and
        # episodes in their natural order within each series. The primary sort is a
        # series-level value (same on every row of a series), so the series stay
        # contiguous and the grouping/tree is preserved; Series/Season/Episode are
        # always appended as tie-breakers to keep the within-series order stable.
        # Plain scriptblock (NOT GetNewClosure) so it reads the current $view_missing: a closure
        # would keep sorting the view from the first load after every refresh.
        # DeferRefresh batches the whole rewrite into ONE refresh. Without it every single
        # SortDescriptions.Add on a bound view re-sorts and re-renders all rows - measured
        # at 1364 ms for these 4 keys over 4912 rows versus 416 ms deferred.
        $apply_sort_missing = {
            if (-not $view_missing) { return }
            $defer = $view_missing.DeferRefresh()
            try
            {
                $view_missing.SortDescriptions.Clear()
                switch ($sort.SelectedIndex)
                {
                    1 { $view_missing.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('SeriesMissing', 'Ascending')) }
                    2 { $view_missing.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('SeriesMissing', 'Descending')) }
                    3 { $view_missing.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('SeriesTotal', 'Ascending')) }
                    4 { $view_missing.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('SeriesTotal', 'Descending')) }
                }
                foreach ($f in 'Series', 'Season', 'Episode')
                {
                    $view_missing.SortDescriptions.Add([System.ComponentModel.SortDescription]::new($f, 'Ascending'))
                }
            }
            finally { $defer.Dispose() }
        }
        $sort.Add_SelectionChanged($apply_sort_missing)
        # Live filter on the series name; re-evaluated on each keystroke via Refresh.
        # The query is split on whitespace and a series matches only if it contains
        # ALL terms (case-insensitive AND), so "office us" matches "The Office (US)".
        # Attached to the view by the bind handler, like the other tabs' predicates.
        $missingFilter = [Predicate[object]] {
            param($item)
            $q = $filter_missing.Text
            if ([string]::IsNullOrWhiteSpace($q)) { return $true }
            foreach ($term in ($q -split '\s+'))
            {
                if ($term -and ($item.Series -notlike "*$term*")) { return $false }
            }
            return $true
        }
        $filter_missing.Add_TextChanged({ if ($view_missing) { $view_missing.Refresh() } })

        # Tab 2 (present files with no recognized season) is populated in the background
        # after the window is shown - its scan over the whole library is slow - so its
        # view and grid are bound later in the scan-completion handler. Here we only set
        # up its sort bar. Icons: updown = A-Z, down/up chevron = many/few first.
        $sort_unknown.ItemsSource = @(
            [WpfSortOption]@{ Icon = [string][char]0xE8CB; Label = $Lang.SortSeriesAz }
            [WpfSortOption]@{ Icon = [string][char]0xE70D; Label = $Lang.SortCountMany }
            [WpfSortOption]@{ Icon = [string][char]0xE70E; Label = $Lang.SortCountFew }
        )
        $sort_unknown.SelectedIndex = 1
        # Reorder the series groups by file count (a series-level value, so each series
        # stays contiguous), Series/Episode as stable tie-breakers. Guarded because the
        # view does not exist until the background scan returns. Plain scriptblock (no
        # GetNewClosure) so it reads the later-assigned $view_unknown live.
        $apply_sort_unknown = {
            if (-not $view_unknown) { return }
            $defer = $view_unknown.DeferRefresh()      # one refresh instead of one per Add
            try
            {
                $view_unknown.SortDescriptions.Clear()
                switch ($sort_unknown.SelectedIndex)
                {
                    1 { $view_unknown.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('SeriesCount', 'Descending')) }
                    2 { $view_unknown.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('SeriesCount', 'Ascending')) }
                }
                foreach ($f in 'Series', 'EpisodeNo', 'File')
                {
                    $view_unknown.SortDescriptions.Add([System.ComponentModel.SortDescription]::new($f, 'Ascending'))
                }
            }
            finally { $defer.Dispose() }
        }
        $sort_unknown.Add_SelectionChanged($apply_sort_unknown)
        # Live series filter for tab 2 (same AND-token search as tab 1). The predicate is
        # attached to $view_unknown once the background scan builds it (see the scan handler);
        # here we just re-run it on each keystroke, guarded until the view exists.
        $unknownFilter = [Predicate[object]] {
            param($item)
            $q = $filter_unknown.Text
            if ([string]::IsNullOrWhiteSpace($q)) { return $true }
            foreach ($term in ($q -split '\s+'))
            {
                if ($term -and ($item.Series -notlike "*$term*")) { return $false }
            }
            return $true
        }
        $filter_unknown.Add_TextChanged({ if ($view_unknown) { $view_unknown.Refresh() } })

        # Tab 3 (orphaned extras) sort bar - same design as tab 2. Grouped by release
        # folder; sort by folder name (A-Z) or by number of orphaned files.
        $sort_extras.ItemsSource = @(
            [WpfSortOption]@{ Icon = [string][char]0xE8CB; Label = $Lang.SortFolderAz }
            [WpfSortOption]@{ Icon = [string][char]0xE70D; Label = $Lang.SortCountMany }
            [WpfSortOption]@{ Icon = [string][char]0xE70E; Label = $Lang.SortCountFew }
        )
        $sort_extras.SelectedIndex = 1
        $apply_sort_extras = {
            if (-not $view_extras) { return }
            $defer = $view_extras.DeferRefresh()      # one refresh instead of one per Add
            try
            {
                $view_extras.SortDescriptions.Clear()
                switch ($sort_extras.SelectedIndex)
                {
                    1 { $view_extras.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('SeriesCount', 'Descending')) }
                    2 { $view_extras.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('SeriesCount', 'Ascending')) }
                }
                foreach ($f in 'Series', 'File')
                {
                    $view_extras.SortDescriptions.Add([System.ComponentModel.SortDescription]::new($f, 'Ascending'))
                }
            }
            finally { $defer.Dispose() }
        }
        $sort_extras.Add_SelectionChanged($apply_sort_extras)
        # Live filter for tab 3 (same AND-token search, matched against the folder label).
        $extrasFilter = [Predicate[object]] {
            param($item)
            $q = $filter_extras.Text
            if ([string]::IsNullOrWhiteSpace($q)) { return $true }
            foreach ($term in ($q -split '\s+'))
            {
                if ($term -and ($item.Series -notlike "*$term*")) { return $false }
            }
            return $true
        }
        $filter_extras.Add_TextChanged({ if ($view_extras) { $view_extras.Refresh() } })

        # Tab 5 (no provider id): flat list, sorted by the DataGrid's own column headers.
        # The search matches the Jellyfin name OR the folder, so a row is findable by either.
        $noIdFilter = [Predicate[object]] {
            param($item)
            $q = $filter_noid.Text
            if ([string]::IsNullOrWhiteSpace($q)) { return $true }
            foreach ($term in ($q -split '\s+'))
            {
                if ($term -and ($item.JellyfinName -notlike "*$term*") -and ($item.Folder -notlike "*$term*")) { return $false }
            }
            return $true
        }
        $filter_noid.Add_TextChanged({ if ($view_noid) { $view_noid.Refresh() } })

        # Tab 6 (folders no library covers): column headers sort it. The search matches the
        # drive label, the Windows path OR the Jellyfin path - a row is findable by whichever
        # of the three one happens to have at hand.
        $orphanFilter = [Predicate[object]] {
            param($item)
            $q = $filter_orphan.Text
            if ([string]::IsNullOrWhiteSpace($q)) { return $true }
            foreach ($term in ($q -split '\s+'))
            {
                if ($term -and ($item.Folder -notlike "*$term*") -and ($item.Drive -notlike "*$term*") -and ($item.JellyfinFolder -notlike "*$term*")) { return $false }
            }
            return $true
        }
        $filter_orphan.Add_TextChanged({ if ($view_orphan) { $view_orphan.Refresh() } })

        # The four findings tabs (Layout, DupSeason, DeadEnd, Subs) share one row shape -
        # Series, Finding, path - so they share the matching rule and differ only in which
        # search box they read. AND over whitespace-separated terms, as everywhere else.
        function Test-FindingRow($Item, [string]$Query)
        {
            if ([string]::IsNullOrWhiteSpace($Query)) { return $true }
            foreach ($term in ($Query -split '\s+'))
            {
                if ($term -and ($Item.Series -notlike "*$term*") -and ($Item.Finding -notlike "*$term*") -and ($Item.JellyfinFolder -notlike "*$term*")) { return $false }
            }
            return $true
        }
        $layoutFilter    = [Predicate[object]] { param($item) Test-FindingRow $item $filter_layout.Text }
        $dupSeasonFilter = [Predicate[object]] { param($item) Test-FindingRow $item $filter_dupseason.Text }
        $dupEpisodeFilter = [Predicate[object]] { param($item) Test-FindingRow $item $filter_dupepisode.Text }
        $dupMovieFilter  = [Predicate[object]] { param($item) Test-FindingRow $item $filter_dupmovie.Text }
        $deadEndFilter   = [Predicate[object]] { param($item) Test-FindingRow $item $filter_deadend.Text }
        $subsFilter      = [Predicate[object]] { param($item) Test-FindingRow $item $filter_subs.Text }
        $staleFilter     = [Predicate[object]] { param($item) Test-FindingRow $item $filter_stale.Text }
        $logFilter       = [Predicate[object]] { param($item) Test-FindingRow $item $filter_log.Text }
        $filter_layout.Add_TextChanged({    if ($script:view_layout)    { $script:view_layout.Refresh() } })
        $filter_dupseason.Add_TextChanged({ if ($script:view_dupseason) { $script:view_dupseason.Refresh() } })
        $filter_deadend.Add_TextChanged({   if ($script:view_deadend)   { $script:view_deadend.Refresh() } })
        $filter_subs.Add_TextChanged({      if ($script:view_subs)      { $script:view_subs.Refresh() } })
        $filter_stale.Add_TextChanged({     if ($script:view_stale)     { $script:view_stale.Refresh() } })
        $filter_log.Add_TextChanged({       if ($script:view_log)       { $script:view_log.Refresh() } })

        # Tab 4 (name-vs-folder mismatch): no sort combobox - the DataGrid's own column-header
        # sorting drives it (see the Sorting handler below). $apply_sort_mismatch applies a sort by any
        # column and ALWAYS appends name + folder as stable secondary keys; it also records the
        # current sort in $script:sort_mismatch_path/Dir so a refresh can restore it. Defaults to overlap
        # ascending, or whatever was active before a refresh.
        $script:sort_mismatch_path = 'OverlapVal'
        $script:sort_mismatch_dir  = [System.ComponentModel.ListSortDirection]::Ascending
        $apply_sort_mismatch = {
            param($path, $dir)
            if (-not $view_mismatch) { return }
            $script:sort_mismatch_path = $path
            $script:sort_mismatch_dir  = $dir
            $defer = $view_mismatch.DeferRefresh()      # one refresh instead of one per Add
            try
            {
                $view_mismatch.SortDescriptions.Clear()
                $view_mismatch.SortDescriptions.Add([System.ComponentModel.SortDescription]::new($path, $dir))
                if ($path -ne 'JellyfinName') { $view_mismatch.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('JellyfinName', [System.ComponentModel.ListSortDirection]::Ascending)) }
                if ($path -ne 'Folder')       { $view_mismatch.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('Folder', [System.ComponentModel.ListSortDirection]::Ascending)) }
            }
            finally { $defer.Dispose() }
            foreach ($c in $grid_mismatch.Columns) { $c.SortDirection = $null }
            $col = @($grid_mismatch.Columns | Where-Object { $_.SortMemberPath -eq $path })[0]
            if ($col) { $col.SortDirection = $dir }
        }
        # Live filter for tab 4: AND-token search matched against the Jellyfin name OR the
        # folder name (so a row is findable by either side).
        $mismatchFilter = [Predicate[object]] {
            param($item)
            $q = $filter_mismatch.Text
            if ([string]::IsNullOrWhiteSpace($q)) { return $true }
            foreach ($term in ($q -split '\s+'))
            {
                if ($term -and ($item.JellyfinName -notlike "*$term*") -and ($item.JellyfinNameUser -notlike "*$term*") -and ($item.Folder -notlike "*$term*")) { return $false }
            }
            return $true
        }
        $filter_mismatch.Add_TextChanged({ if ($view_mismatch) { $view_mismatch.Refresh() }; if ($view4ok) { $view4ok.Refresh() } })

        # ---- Tab 4: "checked & OK" list ----
        # Rows that are flagged as a mismatch but are actually correct (e.g. a German
        # distributor title like "Die Entscheidung - Blade Runner 2" for the folder
        # "Earthkiller.2011") would come back on every scan. Marking such a row moves it to
        # the lower grid and records it - keyed by the item's own folder path - in a JSON
        # file next to the script, so the upper list can be worked down to zero and stays
        # that way. The scan itself is untouched: the split happens here on bind.
        $script:mmAll = $null                      # all rows of the last mismatch scan
        $script:ok_map = @{}                        # folder path (lower-case) -> stored entry
        $script:view4ok = $null
        if ($OkListPath -and (Test-Path -LiteralPath $OkListPath -PathType Leaf))
        {
            try
            {
                # -ErrorAction Stop for the same reason as the state file: this runspace has no
                # $ErrorActionPreference = 'Stop', so a broken file would otherwise leave an
                # empty list behind without a word - and the first "mark as OK" would write
                # that empty list straight over a hand-curated one.
                $ok_raw = Get-Content -LiteralPath $OkListPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                foreach ($e in @($ok_raw))
                {
                    if ($e.FolderPath) { $script:ok_map[$e.FolderPath.ToLowerInvariant()] = $e }
                }
            }
            catch
            {
                & $fail_unreadable_file $OkListPath 'The "checked & OK" list of tab 4' $_.Exception.Message
            }
        }
        $save_ok_list = {
            if (-not $OkListPath) { return }
            try { @($script:ok_map.Values | Sort-Object Folder) | ConvertTo-Json -Depth 3 -AsArray | Set-Content -LiteralPath $OkListPath -Encoding UTF8 }
            catch { Set-Status 'StOkListSaveFailed' $_.Exception.Message }
        }
        # Split the scanned rows into "still to check" (upper grid) and "marked OK" (lower
        # grid) and rebind both. Matching is by folder path, with the bare folder NAME as a
        # fallback so a release folder moved to another disk keeps its mark (its stored path
        # is then rewritten). Stored entries the scan no longer returns are still listed -
        # greyed out and marked "(missing)" - so they are visible and can be removed instead
        # of piling up unseen in the file.
        $rebuild_mismatch = {
            if ($null -eq $script:mmAll) { return }
            $leafMap = @{}
            foreach ($e in $script:ok_map.Values) { if ($e.Folder) { $leafMap[$e.Folder.ToLowerInvariant()] = $e } }
            $pending  = [System.Collections.Generic.List[object]]::new()
            $okRows   = [System.Collections.Generic.List[object]]::new()
            $seen     = @{}          # stored entries the current scan actually matched
            $migrated = $false
            foreach ($r in $script:mmAll)
            {
                $key = if ($r.FolderPath) { $r.FolderPath.ToLowerInvariant() } else { '' }
                $entry = $null
                if ($script:ok_map.ContainsKey($key)) { $entry = $script:ok_map[$key] }
                elseif ($r.Folder -and $leafMap.ContainsKey($r.Folder.ToLowerInvariant()))
                {
                    # Same release folder under a new path (moved between disks / renamed
                    # parent): keep the decision and re-key it to the current path.
                    $entry = $leafMap[$r.Folder.ToLowerInvariant()]
                    if ($entry.FolderPath) { $null = $script:ok_map.Remove($entry.FolderPath.ToLowerInvariant()) }
                    $entry.FolderPath = $r.FolderPath
                    $script:ok_map[$key] = $entry
                    $migrated = $true
                }
                if ($entry)
                {
                    $r | Add-Member -NotePropertyName Reason    -NotePropertyValue ([string]$entry.Reason) -Force
                    $r | Add-Member -NotePropertyName Added     -NotePropertyValue ([string]$entry.Added)  -Force
                    $r | Add-Member -NotePropertyName IsMissing -NotePropertyValue $false -Force
                    $okRows.Add($r)
                    if ($entry.FolderPath) { $seen[$entry.FolderPath.ToLowerInvariant()] = $true }
                }
                else { $pending.Add($r) }
            }
            foreach ($e in @($script:ok_map.Values))
            {
                if ($e.FolderPath -and $seen.ContainsKey($e.FolderPath.ToLowerInvariant())) { continue }
                $okRows.Add([pscustomobject]@{
                    Kind             = ('{0} ({1})' -f $e.Kind, $Lang.Missing)
                    Type             = [string]$e.Type
                    JellyfinName     = [string]$e.Name
                    JellyfinNameUser = [string]$e.Name
                    Folder           = [string]$e.Folder
                    Reason           = [string]$e.Reason
                    Added            = [string]$e.Added
                    FolderPath       = [string]$e.FolderPath
                    Path             = $null
                    IsMissing        = $true
                })
            }
            if ($migrated) { & $save_ok_list }
            $script:view_mismatch = [System.Windows.Data.CollectionViewSource]::GetDefaultView($pending.ToArray())
            $view_mismatch.Filter = $mismatchFilter
            $grid_mismatch.ItemsSource = $view_mismatch
            & $apply_sort_mismatch $script:sort_mismatch_path $script:sort_mismatch_dir
            $script:view4ok = [System.Windows.Data.CollectionViewSource]::GetDefaultView($okRows.ToArray())
            $view4ok.Filter = $mismatchFilter
            # Bind before sorting - see the note in the tab-refresh handler: a rebind clears
            # the view's SortDescriptions, so sorting first loses the order on every refresh.
            $grid_mismatch_ok.ItemsSource = $view4ok
            $view4ok.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('Folder', [System.ComponentModel.ListSortDirection]::Ascending))
            $tab_mismatch.Header = '{0} ({1})' -f $Lang.TabMismatchHeader, $pending.Count
            $ok_label.Text = '{0} ({1})' -f $Lang.TabMismatchOkLabel, $okRows.Count
            & $update_title
        }
        # Everything needed to judge a mis-identification, as one block for the clipboard:
        # the FRESH item record (a direct Ids= lookup - the bulk enumeration can serve stale
        # names), the library's metadata fetcher order (whichever provider is first won the
        # match, so it says whether an AniList/AniDB sentinel is needed) and the .nfo files
        # in the folder (a scene .nfo carrying an IMDb link poisons the identification).
        # The library owning a server-side path plus its ENABLED metadata fetcher order for
        # that item type (MetadataFetcherOrder would also list disabled ones). The first
        # fetcher wins a match, which is what makes a wrong name explainable.
        function Get-LibraryFetcherLine($serverPath, $type, $libs)
        {
            if (-not $serverPath) { return '(no path)' }
            try
            {
                # NB assign first: this endpoint's JSON array comes back as ONE object[], so
                # @(Invoke-RestMethod ...) inline would iterate all libraries at once.
                if (-not $libs) { $libs = Invoke-RestMethod -Uri "$ServerUrl/Library/VirtualFolders" -Headers $headers -TimeoutSec 30 -ErrorAction Stop }
                $p = ($serverPath -replace '\\', '/')
                $lib = $null
                foreach ($v in @($libs))
                {
                    foreach ($loc in @($v.Locations))
                    {
                        $l = ($loc -replace '\\', '/').TrimEnd('/')
                        if ($p -ieq $l -or $p.StartsWith("$l/", [System.StringComparison]::OrdinalIgnoreCase)) { $lib = $v; break }
                    }
                    if ($lib) { break }
                }
                if (-not $lib) { return '(no library found)' }
                $to = @($lib.LibraryOptions.TypeOptions | Where-Object { $_.Type -eq $type })[0]
                return '{0} - {1}-Fetcher: {2}' -f $lib.Name, $type, (@($to.MetadataFetchers) -join ' > ')
            }
            catch { return '(not determinable)' }
        }
        # The .nfo files in a Windows folder: size, XML vs. scene text, and any IMDb id in
        # them (a scene .nfo with a wrong IMDb link poisons the identification).
        function Get-NfoLine($winFolder)
        {
            if (-not $winFolder) { return '(no Windows path)' }
            if (-not (Test-Path -LiteralPath $winFolder)) { return '(folder not reachable)' }
            $nfos = @(Get-ChildItem -LiteralPath $winFolder -File -Filter '*.nfo' -ErrorAction SilentlyContinue)
            if ($nfos.Count -eq 0) { return '(none)' }
            # Collapsed by (size, kind, imdb id). A season folder holds one scene .nfo per
            # episode, all byte-identical in shape - listing twelve of them spelled out gave a
            # 1,700-character line that hid every other field of the diagnosis. What matters is
            # how many there are and what is IN them, not each file name.
            $described = @($nfos | ForEach-Object {
                $c = ''
                try { $c = Get-Content -LiteralPath $_.FullName -Raw -ErrorAction Stop } catch { }
                $kind = if ($c -match '</(movie|tvshow|episodedetails)>') { 'XML' } else { 'Text' }
                $tt = if ($c) { (@([regex]::Matches($c, 'tt\d{7,8}') | ForEach-Object { $_.Value }) | Select-Object -Unique) -join ',' } else { '' }
                [pscustomobject]@{
                    Name = $_.Name
                    Sig  = '{0:N0} B, {1}{2}' -f $_.Length, $kind, $(if ($tt) { ", contains $tt" } else { '' })
                }
            })
            (@($described | Group-Object Sig | ForEach-Object {
                if ($_.Count -eq 1) { '{0} ({1})' -f $_.Group[0].Name, $_.Name }
                else { '{0}x ({1}), e.g. {2}' -f $_.Count, $_.Name, $_.Group[0].Name }
            })) -join ' | '
        }
        # $libs (the /Library/VirtualFolders response) is passed in when several rows are
        # diagnosed at once, so that call is made once instead of per row.
        function Get-MismatchDiagnosis($row, $libs)
        {
            if (-not $row) { return $null }
            $item = $null
            if ($row.SeriesId)
            {
                try { $item = @((Invoke-RestMethod -Uri "$ServerUrl/Items?Ids=$($row.SeriesId)&Fields=Path,ProviderIds,OriginalTitle,ProductionYear" -Headers $headers -TimeoutSec 30 -ErrorAction Stop).Items)[0] }
                catch { }
            }
            $lines = [System.Collections.Generic.List[string]]::new()
            # The user-scoped name only says something where merging can happen (tab 4): blank
            # there means "merged non-survivor". Tab 5 rows have no provider id, so they are
            # never merged - those rows omit the property entirely and the line is left out,
            # rather than printing a field that can only ever be empty.
            $name = if ($item) { $item.Name } else { $row.JellyfinName }
            if ($row.PSObject.Properties.Name -contains 'JellyfinNameUser')
            {
                $lines.Add(('[{0}] Name (no user): {1} | Name (user): {2}' -f $row.Type, $name, $row.JellyfinNameUser))
            }
            else
            {
                $lines.Add(('[{0}] Name: {1}' -f $row.Type, $name))
            }
            if ($item -and $item.OriginalTitle) { $lines.Add(('Original : {0} ({1})' -f $item.OriginalTitle, $item.ProductionYear)) }
            $lines.Add(('Folder   : {0}' -f $row.Folder))
            $win = if ($row.FolderPath) { ConvertTo-LocalPath $row.FolderPath $PathMappings } else { $null }
            $lines.Add(('Windows  : {0}' -f $(if ($win) { $win } else { '(no path mapping)' })))
            $lines.Add(('Jellyfin : {0}' -f $row.FolderPath))
            # An item with no id at all still HAS a ProviderIds object - an empty one, which
            # joins to an empty string. So decide on the joined TEXT, not on the property,
            # or exactly the tab-5 case prints a blank instead of "(none)".
            $idText = if ($item -and $item.ProviderIds) { (($item.ProviderIds.PSObject.Properties | ForEach-Object { '{0}={1}' -f $_.Name, $_.Value }) -join ', ') } else { '' }
            $lines.Add(('IDs      : {0}' -f $(if ($idText) { $idText } else { '(none)' })))
            $lines.Add(('Library  : {0}' -f (Get-LibraryFetcherLine $row.FolderPath $row.Type $libs)))
            $lines.Add(('NFOs     : {0}' -f (Get-NfoLine $win)))
            $url = Get-UnknownSeriesUrl $row
            if ($url) { $lines.Add(('URL      : {0}' -f $url)) }
            $lines -join [Environment]::NewLine
        }
        # Tab 2 rows: a present episode Jellyfin could not put in a season. Jellyfin derives
        # season/episode from the FILE NAME, so what matters here is how the files are named -
        # hence the file, the parsed numbers, how many files of the series are affected and a
        # few sibling names to show the naming pattern.
        #
        # Of those numbers only the EPISODE is measured. The tab selects on a missing season,
        # so that half is a constant; printed bare it sat beside a real value and read exactly
        # like one.
        function Get-EpisodeDiagnosis($row, $libs)
        {
            if (-not $row) { return $null }
            $series = $null
            if ($row.SeriesId)
            {
                try { $series = @((Invoke-RestMethod -Uri "$ServerUrl/Items?Ids=$($row.SeriesId)&Fields=Path,ProviderIds" -Headers $headers -TimeoutSec 30 -ErrorAction Stop).Items)[0] }
                catch { }
            }
            $serverFolder = if ($row.Path) { ($row.Path -replace '[\\/]+$', '') -replace '[\\/][^\\/]+$', '' } else { $null }
            $win = if ($row.Path) { ConvertTo-LocalFolder $row.Path } else { $null }
            $lines = [System.Collections.Generic.List[string]]::new()
            $lines.Add(('[Episode without season] Series: {0} ({1} file(s) affected)' -f $row.Series, $row.SeriesCount))
            $lines.Add(('File     : {0}' -f $row.File))
            $lines.Add(('Title    : {0}' -f $row.Title))
            $lines.Add(('Numbers  : season=(none - this tab selects on that)  episode={0}' -f $row.EpisodeLabel))
            $lines.Add(('Windows  : {0}' -f $(if ($win) { $win } else { '(no path mapping)' })))
            $lines.Add(('Jellyfin : {0}' -f $serverFolder))
            $sIdText = if ($series -and $series.ProviderIds) { (($series.ProviderIds.PSObject.Properties | ForEach-Object { '{0}={1}' -f $_.Name, $_.Value }) -join ', ') } else { '' }
            $lines.Add(('SeriesIds: {0}' -f $(if ($sIdText) { $sIdText } else { '(none)' })))
            $lines.Add(('Library  : {0}' -f (Get-LibraryFetcherLine $serverFolder 'Series' $libs)))
            if ($win -and (Test-Path -LiteralPath $win))
            {
                $videos = @(Get-ChildItem -LiteralPath $win -File -ErrorAction SilentlyContinue |
                          Where-Object { $_.Extension -match '^\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg)$' })
                $lines.Add(('Files    : {0} video(s), e.g. {1}' -f $videos.Count, ((@($videos | Select-Object -First 3 | ForEach-Object { $_.Name })) -join ' | ')))
            }
            $lines.Add(('NFOs     : {0}' -f (Get-NfoLine $win)))
            $url = Get-UnknownSeriesUrl $row
            if ($url) { $lines.Add(('URL      : {0}' -f $url)) }
            $lines -join [Environment]::NewLine
        }
        # Ctrl+D / context menu on the tab-2 grid, both tab-4 grids and the tab-5 grid:
        # collect and copy the block(s). Several selected rows are copied as one text,
        # separated by a rule.
        $copy_diag = {
            param($rows)
            $sel = @($rows)
            if ($sel.Count -eq 0) { Set-Status 'StSelectRow'; return }
            $window.Cursor = [System.Windows.Input.Cursors]::Wait
            try
            {
                $libs = $null
                try { $libs = Invoke-RestMethod -Uri "$ServerUrl/Library/VirtualFolders" -Headers $headers -TimeoutSec 30 -ErrorAction Stop } catch { }
                # Tab 4 AND tab 5 rows carry FolderPath (an item), tab 2 rows an episode file.
                # The item diagnosis fits both: it reports ids, fetcher order and NFOs - which
                # is exactly what a row without any provider id needs.
                $blocks = @($sel | ForEach-Object {
                    if ($_.PSObject.Properties.Name -contains 'FolderPath') { Get-MismatchDiagnosis $_ $libs }
                    else { Get-EpisodeDiagnosis $_ $libs }
                } | Where-Object { $_ })
            }
            finally { $window.Cursor = $null }
            if ($blocks.Count -eq 0) { Set-Status 'StNoDiagnosis'; return }
            $text = $blocks -join ([Environment]::NewLine + [Environment]::NewLine + ('-' * 60) + [Environment]::NewLine + [Environment]::NewLine)
            Write-JfLine 'info' "Diagnosis:`n$text"
            if (Set-Clipboard-Text $text)
            {
                # $copy_diag serves tabs 2, 4 and 5, whose rows have different shapes: tab 4
                # and 5 carry Folder, tab 2 carries File and Series instead. Take whichever
                # is there rather than assuming one of them.
                if ($blocks.Count -eq 1)
                {
                    $label = @('Folder', 'File', 'Series') | ForEach-Object { Get-Prop $sel[0] $_ } |
                             Where-Object { $_ } | Select-Object -First 1
                    Set-Status 'StDiagCopied' $label
                }
                else { Set-Status 'StDiagCopiedMany' $blocks.Count }
            }
        }
        $grid_mismatch.ContextMenu.Items[0].Add_Click({ & $copy_diag $grid_mismatch.SelectedItems })
        $grid_mismatch_ok.ContextMenu.Items[0].Add_Click({ & $copy_diag $grid_mismatch_ok.SelectedItems })
        $grid_unknown.ContextMenu.Items[0].Add_Click({ & $copy_diag $grid_unknown.SelectedItems })
        $grid_noid.ContextMenu.Items[0].Add_Click({ & $copy_diag $grid_noid.SelectedItems })

        $btn_mismatch_ok.Add_Click({
            $sel = @($grid_mismatch.SelectedItems)
            if ($sel.Count -eq 0) { Set-Status 'StSelectRowUpper'; return }
            $reason = $ok_reason.Text.Trim()
            # InvariantCulture is not decoration here: this date goes into the OK list on
            # disk, and ToString('yyyy-MM-dd') formats in the machine's CALENDAR. Measured
            # under ar-SA it writes 1448-02-16 for the same instant, which would sort and
            # compare as nonsense on any other machine. Anything persisted or handed on gets
            # the invariant culture, on the way out and on the way back.
            $today  = (Get-Date).ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
            foreach ($r in $sel)
            {
                if (-not $r.FolderPath) { continue }
                $script:ok_map[$r.FolderPath.ToLowerInvariant()] = [pscustomobject]@{
                    FolderPath = $r.FolderPath
                    Name       = $r.JellyfinName
                    Folder     = $r.Folder
                    Kind       = $r.Kind
                    Type       = $r.Type
                    Reason     = $reason
                    Added      = $today
                }
            }
            & $save_ok_list
            $ok_reason.Text = ''
            & $rebuild_mismatch
            Set-Status 'StMarkedOk' $sel.Count
        })
        $btn_mismatch_undo.Add_Click({
            $sel = @($grid_mismatch_ok.SelectedItems)
            if ($sel.Count -eq 0) { Set-Status 'StSelectRowLower'; return }
            foreach ($r in $sel)
            {
                if ($r.FolderPath) { $script:ok_map.Remove($r.FolderPath.ToLowerInvariant()) }
            }
            & $save_ok_list
            & $rebuild_mismatch
            Set-Status 'StMovedBack' $sel.Count
        })

        $window.Add_ContentRendered({
            # Put focus in the active tab's filter box so you can type immediately (caret
            # after any restored search term on the missing tab).
            # Straight out of the table, matched on the selected TabItem. It used to be an
            # if-chain over tab numbers falling through to tab 2's box, so the tabs added
            # later put the caret in a box belonging to a different tab; a hand-written
            # switch over names had the same failure mode, one tab later. This cannot be
            # out of date, because the table is what built the tabs.
            $sel_tab = $tabs.SelectedItem
            $box = $null
            foreach ($e in $script:tab_ui.Values) { if ($e.Tab -eq $sel_tab) { $box = $e.Filter; break } }
            if ($box)
            {
                $box.CaretIndex = $box.Text.Length
                $null = $box.Focus()
            }
        })

        # The row object under a double-click (walk up to the DataGridRow). A group
        # header hits no DataGridRow, so headers return $null and thus do nothing.
        function Get-RowFromEvent($e)
        {
            $dep = $e.OriginalSource
            while ($dep -and $dep -isnot [System.Windows.Controls.DataGridRow])
            {
                if ($dep -is [System.Windows.Media.Visual] -or $dep -is [System.Windows.Media.Media3D.Visual3D])
                {
                    $dep = [System.Windows.Media.VisualTreeHelper]::GetParent($dep)
                }
                else { $dep = $null }
            }
            if ($dep) { $dep.Item } else { $null }
        }

        # Open a folder - or, if it is gone, the nearest ancestor that still exists. A path
        # that no longer resolves is usually only wrong in its last part or two: a release
        # folder renamed, a season folder never created, a quality subfolder removed. Landing
        # in the parent puts you where you can look, which beats a message saying nothing is
        # there. The status line names both, so it stays obvious that the exact folder was
        # missing.
        function Open-FolderOrParent([string]$dir)
        {
            if (-not $dir) { Set-Status 'StNoFilePath'; return }
            if (Test-Path -LiteralPath $dir)
            {
                Set-Status 'StOpening' $dir
                $null = Start-Detached 'explorer.exe' @($dir)
                return
            }
            $up = $dir
            while ($true)
            {
                $parent = Split-Path $up -Parent
                # Stops at the UNC share root: Split-Path '\\host\I$' returns nothing.
                if (-not $parent -or $parent -eq $up) { break }
                $up = $parent
                if (Test-Path -LiteralPath $up)
                {
                    Set-Status 'StOpenedParent' $dir, $up
                    $null = Start-Detached 'explorer.exe' @($up)
                    return
                }
            }
            Set-Status 'StFolderUnreachable' $dir
        }

        # Open the row's season folder in Explorer (also logs the season URL).
        function Open-SeasonFolder($row)
        {
            $url = Get-SeasonUrl $row
            if ($url) { Write-JfLine 'info' "Jellyfin: $url" }
            $dir = Resolve-SeasonFolder $row
            if (-not $dir) { return }
            Open-FolderOrParent $dir
        }

        # Double-click an episode row opens its season folder (same as the button).
        $grid_missing.Add_MouseDoubleClick({
            param($s, $e)
            $row = Get-RowFromEvent $e
            if (-not $row) { Set-Status 'StDblEpisodeRow'; return }
            Open-SeasonFolder $row
        })

        # Open the folder that contains a file (tab 2 rows carry a real path directly,
        # so no season lookup is needed). Shared by the double-click and the toolbar.
        function Open-FileFolder($path)
        {
            if (-not $path) { Set-Status 'StNoFilePath'; return }
            $dir = ConvertTo-LocalFolder $path
            if (-not $dir) { Set-Status 'StNoMappingForPath' $path; return }
            Open-FolderOrParent $dir
        }

        # The Jellyfin web page for a tab 2 row's series (these episodes have no season,
        # so the series page is the useful target - that is where you fix the ordering).
        function Get-UnknownSeriesUrl($row)
        {
            if ($row -and $row.SeriesId) { "$ServerUrl/web/#/details?id=$($row.SeriesId)&serverId=$ServerId" } else { $null }
        }

        # The on-disk release folder name for a tab 2 row (for Everything searches).
        function Get-UnknownReleaseFolder($row)
        {
            if ($row -and $row.Path) { $dir = ConvertTo-LocalFolder $row.Path; if ($dir) { return (Split-Path $dir -Leaf) } }
            return $null
        }

        # Tab 2: double-click an unassigned file opens its containing folder.
        $grid_unknown.Add_MouseDoubleClick({
            param($s, $e)
            $row = Get-RowFromEvent $e
            if (-not $row) { Set-Status 'StDblFileRow'; return }
            Open-FileFolder $row.Path
        })

        # Tab 2: type-to-filter and Tab-to-filter, mirroring the missing-episodes grid.
        $grid_unknown.Add_PreviewTextInput({
            param($s, $e)
            if ([string]::IsNullOrEmpty($e.Text)) { return }
            $filter_unknown.Text += $e.Text
            $null = $filter_unknown.Focus()
            $filter_unknown.CaretIndex = $filter_unknown.Text.Length
            $e.Handled = $true
        })
        $grid_unknown.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'D' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::Control) {
                & $copy_diag $grid_unknown.SelectedItems
                $e.Handled = $true
                return
            }
            if ($e.Key -eq 'Tab' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::None) {
                $null = $filter_unknown.Focus()
                $filter_unknown.CaretIndex = $filter_unknown.Text.Length
                $e.Handled = $true
            }
        })

        # Tab 3: double-click opens the extra's containing folder; type/Tab to filter.
        $grid_extras.Add_MouseDoubleClick({
            param($s, $e)
            $row = Get-RowFromEvent $e
            if (-not $row) { Set-Status 'StDblFileRow'; return }
            Open-FileFolder $row.Path
        })
        $grid_extras.Add_PreviewTextInput({
            param($s, $e)
            if ([string]::IsNullOrEmpty($e.Text)) { return }
            $filter_extras.Text += $e.Text
            $null = $filter_extras.Focus()
            $filter_extras.CaretIndex = $filter_extras.Text.Length
            $e.Handled = $true
        })
        $grid_extras.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'Tab' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::None) {
                $null = $filter_extras.Focus()
                $filter_extras.CaretIndex = $filter_extras.Text.Length
                $e.Handled = $true
            }
        })

        # Tab 5: double-click opens the item's folder; type/Tab to filter, same as the others.
        $grid_noid.Add_MouseDoubleClick({
            param($s, $e)
            $row = Get-RowFromEvent $e
            if (-not $row) { Set-Status 'StDblRow'; return }
            Open-FileFolder $row.Path
        })
        # Tab 6: the rows already carry a finished Windows path, so no mapping is needed.
        # A row in the lower group points at a folder that is GONE - that is the finding,
        # so say it in the status bar instead of doing nothing.
        $grid_orphan.Add_MouseDoubleClick({
            param($s, $e)
            $row = Get-RowFromEvent $e
            if (-not $row -or $row.IsPlaceholder -or -not $row.Folder) { Set-Status 'StDblRow'; return }
            Open-FolderOrParent $row.Folder
        })
        $grid_orphan.Add_PreviewTextInput({
            param($s, $e)
            if ([string]::IsNullOrEmpty($e.Text)) { return }
            $filter_orphan.Text += $e.Text
            $null = $filter_orphan.Focus()
            $filter_orphan.CaretIndex = $filter_orphan.Text.Length
            $e.Handled = $true
        })
        $grid_orphan.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'Tab' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::None) {
                $null = $filter_orphan.Focus()
                $filter_orphan.CaretIndex = $filter_orphan.Text.Length
                $e.Handled = $true
            }
        })

        # ---- The findings tabs: Layout, DupSeason, DeadEnd, Subs, Stale, Log ----
        # Same row shape, same behaviour, so they are wired ONCE in a loop over the table
        # instead of once per tab by hand. Hand-written copies is precisely how the Setup
        # tab ended up without a zoomed context menu and without stored column widths - and
        # why adding two tabs here costs one entry in this list rather than six new blocks.
        #
        # None of the handlers captures its grid: the three input events get it as $s, and
        # the context menu carries it in the MenuItem's Tag. A loop that captured $g in the
        # scriptblock would give them all the LAST grid - the classic loop-capture bug, and
        # a silent one, because the menu would still open.
        $finding_tab_keys = @('Layout', 'DupSeason', 'DupEpisode', 'DupMovie', 'DeadEnd', 'Subs', 'Stale', 'Log')

        # Their rows come from different scans, so the path is a Jellyfin one (the API
        # checks) or already a Windows one (the disk checks) - and a language-mismatch row
        # points at a FILE, not at a folder.
        function Open-FindingRowFolder($row)
        {
            if (-not $row -or $row.IsPlaceholder -or -not $row.JellyfinFolder) { Set-Status 'StDblRow'; return }
            $raw = [string]$row.JellyfinFolder
            $dir = if ($raw -match '^(\\\\|[A-Za-z]:)') { $raw } else { ConvertTo-LocalPath $raw $PathMappings }
            if (-not $dir) { Set-Status 'StNoMappingForPath' $raw; return }
            if (Test-Path -LiteralPath $dir -PathType Leaf) { $dir = Split-Path $dir -Parent }
            Open-FolderOrParent $dir
        }
        # These rows already say everything there is to say, so the diagnosis is the row
        # itself rather than a fresh server query - plus the Windows path, which is what one
        # actually needs to go and look. The count is stripped off the group label: it belongs
        # to the whole group, not to this one line.
        $copy_diag_finding = {
            param($rows)
            $sel = @($rows | Where-Object { $_ -and -not $_.IsPlaceholder })
            if ($sel.Count -eq 0) { Set-Status 'StSelectRow'; return }
            $blocks = @($sel | ForEach-Object {
                $lines = [System.Collections.Generic.List[string]]::new()
                $lines.Add(('[{0}] {1}' -f ($_.Group -replace '\s*\(\d+\)\s*$', ''), $_.Series))
                $lines.Add(('Finding : {0}' -f $_.Finding))
                $raw = [string]$_.JellyfinFolder
                if ($raw)
                {
                    $lines.Add(('Path    : {0}' -f $raw))
                    if ($raw -notmatch '^(\\\\|[A-Za-z]:)')
                    {
                        $win = ConvertTo-LocalPath $raw $PathMappings
                        $lines.Add(('Windows : {0}' -f $(if ($win) { $win } else { '(no path mapping)' })))
                    }
                }
                $lines -join [Environment]::NewLine
            })
            $text = $blocks -join ([Environment]::NewLine + [Environment]::NewLine + ('-' * 60) + [Environment]::NewLine + [Environment]::NewLine)
            Write-JfLine 'info' "Diagnosis:`n$text"
            if (Set-Clipboard-Text $text)
            {
                if ($blocks.Count -eq 1) { Set-Status 'StDiagCopied' $sel[0].Series }
                else { Set-Status 'StDiagCopiedMany' $blocks.Count }
            }
        }
        # Which search box belongs to which grid, so a handler can find it from $s alone.
        $script:filter_of_grid = @{}
        foreach ($k in $finding_tab_keys) { $script:filter_of_grid[$script:tab_ui[$k].Grid] = $script:tab_ui[$k].Filter }
        $focus_filter_of = {
            param($grid)
            $box = $script:filter_of_grid[$grid]
            if (-not $box) { return $null }
            $null = $box.Focus()
            $box.CaretIndex = $box.Text.Length
            $box
        }
        foreach ($k in $finding_tab_keys)
        {
            $g = $script:tab_ui[$k].Grid
            $g.Add_MouseDoubleClick({ param($s, $e) Open-FindingRowFolder (Get-RowFromEvent $e) })
            # A right-click does NOT select a row in a WPF DataGrid. Without this, opening
            # the context menu on an unselected row leaves SelectedItems empty, so every
            # entry in that menu acts on nothing - it looks like the menu is broken rather
            # than like a missing selection. Costly here because one of those entries is
            # the removal.
            #
            # An existing multi-row selection is left alone: right-clicking INSIDE it must
            # keep all of it, which is what one expects when removing several at once.
            $g.Add_PreviewMouseRightButtonDown({
                param($s, $e)
                $item = Get-RowFromEvent $e
                if ($null -eq $item) { return }        # header, scrollbar, empty space
                if ($s.SelectedItems -contains $item) { return }
                $s.SelectedItem = $item
                # ...and take focus. Without it the grid selects the row but draws it in the
                # "inactive selection" grey, which on this theme is almost invisible - the
                # menu then acts on a row the user cannot see is chosen. Reported exactly
                # that way: "the row is not highlighted, but the next window shows the right
                # data".
                $null = $s.Focus()
            })
            $g.ContextMenu.Items[0].Tag = $g
            $g.ContextMenu.Items[0].Add_Click({ param($s, $e) & $copy_diag_finding $s.Tag.SelectedItems })
            $g.Add_PreviewTextInput({
                param($s, $e)
                if ([string]::IsNullOrEmpty($e.Text)) { return }
                $box = $script:filter_of_grid[$s]
                if (-not $box) { return }
                $box.Text += $e.Text
                $null = & $focus_filter_of $s
                $e.Handled = $true
            })
            $g.Add_PreviewKeyDown({
                param($s, $e)
                if ($e.Key -eq 'D' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::Control) {
                    & $copy_diag_finding $s.SelectedItems
                    $e.Handled = $true
                    return
                }
                if ($e.Key -eq 'Tab' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::None) {
                    if (& $focus_filter_of $s) { $e.Handled = $true }
                }
            })
        }

        $grid_noid.Add_PreviewTextInput({
            param($s, $e)
            if ([string]::IsNullOrEmpty($e.Text)) { return }
            $filter_noid.Text += $e.Text
            $null = $filter_noid.Focus()
            $filter_noid.CaretIndex = $filter_noid.Text.Length
            $e.Handled = $true
        })
        $grid_noid.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'D' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::Control) {
                & $copy_diag $grid_noid.SelectedItems
                $e.Handled = $true
                return
            }
            if ($e.Key -eq 'Tab' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::None) {
                $null = $filter_noid.Focus()
                $filter_noid.CaretIndex = $filter_noid.Text.Length
                $e.Handled = $true
            }
        })

        # Tab 4: double-click opens the item's folder (rows carry a synthesised path whose
        # parent is the item's own folder); type/Tab to filter.
        $grid_mismatch.Add_MouseDoubleClick({
            param($s, $e)
            $row = Get-RowFromEvent $e
            if (-not $row) { Set-Status 'StDblRow'; return }
            Open-FileFolder $row.Path
        })
        # Same double-click behaviour for the "checked & OK" list below it.
        $grid_mismatch_ok.Add_MouseDoubleClick({
            param($s, $e)
            $row = Get-RowFromEvent $e
            if (-not $row) { Set-Status 'StDblRow'; return }
            Open-FileFolder $row.Path
        })
        $grid_mismatch.Add_PreviewTextInput({
            param($s, $e)
            if ([string]::IsNullOrEmpty($e.Text)) { return }
            $filter_mismatch.Text += $e.Text
            $null = $filter_mismatch.Focus()
            $filter_mismatch.CaretIndex = $filter_mismatch.Text.Length
            $e.Handled = $true
        })
        $grid_mismatch.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'D' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::Control) {
                & $copy_diag $grid_mismatch.SelectedItems
                $e.Handled = $true
                return
            }
            if ($e.Key -eq 'Tab' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::None) {
                $null = $filter_mismatch.Focus()
                $filter_mismatch.CaretIndex = $filter_mismatch.Text.Length
                $e.Handled = $true
            }
        })
        $grid_mismatch_ok.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'D' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::Control) {
                & $copy_diag $grid_mismatch_ok.SelectedItems
                $e.Handled = $true
            }
        })
        # Number the rows in the row-header gutter (1-based, in the current sort/filter
        # order) so a row can be located quickly by its position. GetIndex() is the row's
        # index in the (sorted, filtered) view, so it renumbers on re-sort automatically.
        $grid_mismatch.Add_LoadingRow({ param($s, $e) $e.Row.Header = [string]($e.Row.GetIndex() + 1) })
        # Column-header sorting: sort by the clicked column, then ALWAYS by folder as a stable
        # secondary key (so e.g. Archer's seasons come out S01..S14, not shuffled). Overlap
        # sorts by its numeric value (SortMemberPath=OverlapVal), not the "0 %" text.
        $grid_mismatch.Add_Sorting({
            param($s, $e)
            if (-not $view_mismatch) { return }
            $path = $e.Column.SortMemberPath
            $dir = if ($e.Column.SortDirection -eq [System.ComponentModel.ListSortDirection]::Ascending) { [System.ComponentModel.ListSortDirection]::Descending } else { [System.ComponentModel.ListSortDirection]::Ascending }
            & $apply_sort_mismatch $path $dir
            $e.Handled = $true
        })

        # Typing while the grid has focus should filter, not trigger the grid's built-in
        # type-ahead. Redirect the character into the filter box and move focus there.
        $grid_missing.Add_PreviewTextInput({
            param($s, $e)
            if ([string]::IsNullOrEmpty($e.Text)) { return }
            $filter_missing.Text += $e.Text
            $null = $filter_missing.Focus()
            $filter_missing.CaretIndex = $filter_missing.Text.Length
            $e.Handled = $true
        })

        # Tab from the grid moves focus to the filter box (the DataGrid otherwise eats
        # Tab for cell navigation, which is useless in this read-only grid).
        $grid_missing.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'Tab' -and [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::None) {
                $null = $filter_missing.Focus()
                $filter_missing.CaretIndex = $filter_missing.Text.Length
                $e.Handled = $true
            }
        })

        # Reload from Jellyfin, in place - the window never closes. "Refresh" re-runs
        # every tab's scan, "Refresh tab" only the active one. Both go through
        # $start_scans, so there is exactly ONE load path: whatever the initial load does,
        # a refresh does identically, and filter text, sorting, column widths, the splitter
        # position and the selected tab simply stay as they are.
        # Start order, not tab order: tab 6 walks the file system and is done in about a
        # second, while the others query Jellyfin. Starting it second means its count is
        # there almost immediately instead of last, and it costs the others nothing - each
        # scan has its own runspace and they run side by side.
        # Same list as the initial load below. 'SubsFolders' and 'LogErrors' are left out on
        # purpose - the first walks the shares and takes two minutes, the second pulls 30 MB
        # of log over HTTP. Both have their own button.
        # Set-Status BEFORE the scans start, not after: the scans print their own "started"
        # line from the runspace, so reporting afterwards put the announcement below the seven
        # lines it announces.
        $btn_refresh.Add_Click({ Set-Status 'StRefreshAll'; & $start_scans $script:auto_scans })
        # Whichever tab is in front, by name - so this keeps working when the tabs move.
        $btn_refresh_tab.Add_Click({
            $key = & $selected_tab_key
            if ($key) { Set-Status 'StRefreshTab'; & $start_scans $key }
        })

        # The Subtitles tab's folder checks. Disabled while running so a second click cannot
        # start a parallel walk over the same shares; re-enabled where that scan binds.
        $btn_scan_folders.Add_Click({
            $btn_scan_folders.IsEnabled = $false
            Set-Status 'StScanFolders'
            & $start_scans 'SubsFolders'
        })

        # The Log tab's fetch. Same shape as the button above: disabled while it runs, and
        # re-enabled where that scan binds.
        $btn_scan_log.Add_Click({
            $btn_scan_log.IsEnabled = $false
            Set-Status 'StScanLog'
            & $start_scans 'LogErrors'
        })

        # ---- "Remove from Jellyfin", on the Gone-from-disk tab only ----
        # The one destructive thing this tool can do, so it is built to be hard to regret.
        #
        # DELETE /Items/{id} passes DeleteOptions { DeleteFileLocation = true } (read in
        # LibraryController.cs of release-10.11.z, 2026-07-31) - it deletes the FILE too.
        # On this tab that is meant to be harmless because the path is gone by definition,
        # but the rows are as old as the last scan and a folder can have come back since.
        # So every path is re-checked against the disk immediately before anything happens,
        # and one that exists again blocks the whole removal rather than skipping quietly.
        #
        # Order is deepest-first (built in the scan): children go one call at a time before
        # their parent. Handing Jellyfin the parent alone would make IT delete the children
        # as one batch, which is the case that trips #16120 on 10.11.x.
        # The JFLint route that removes the entry and leaves the file alone, because it
        # passes DeleteOptions { DeleteFileLocation = false, DeleteFromExternalProvider =
        # false }. Written down ONCE: the plugin side is being built as this is written, and
        # if it ends up under a different name this is the single line to change.
        # Contract, from HANDOVER-jflint-delete-keep-file.md:
        #   204  removed          410  no such item ("already gone")
        #   404  no such ROUTE -> plugin absent, fall back to DELETE /Items/{id}
        $script:remove_route = 'DeleteItemKeepFile'

        # ($script:remove_win is declared up with the other window state, before the state
        # file is read - see the comment there.)

        # Children before parents. The route answers 409 for a folder that still has
        # descendants, so this order is a requirement and not a preference - and the type
        # is what says it, not the path: a virtual season has no path to be longer or
        # shorter than anything. Path length only breaks ties within one type.
        $script:type_rank = @{ Episode = 0; Season = 1; Series = 2 }
        $order_victims = {
            param($list)
            # Depth by path length, falling back to the Jellyfin path: items picked up by
            # ItemsByPathDB carry no Windows path, and without the fallback every one of
            # them would tie at length 0 - so an episode could sort after the folder holding
            # it. A generic Folder ranks 0 like a leaf, which is right: what matters is that
            # it precedes its Series, and the path length settles the rest.
            @($list | Sort-Object `
                @{ Expression = { if ($script:type_rank.ContainsKey($_.Type)) { $script:type_rank[$_.Type] } else { 0 } } },
                @{ Expression = { if ($_.WinPath) { "$($_.WinPath)".Length } else { "$($_.Path)".Length } }; Descending = $true })
        }

        # Everything Jellyfin holds below a folder, whether or not it has a path.
        #
        # The scan cannot supply this. It lists items whose PATH is gone, and a virtual item
        # has no path at all - so a stale series keeps its virtual seasons, and the route
        # rightly refuses to delete a parent that still has children. Measured on live data
        # before the first run: Royal Pains had 14 descendants against 13 in the scan's list,
        # the odd one out being a virtual "Season 1". Two of four folder rows would have
        # failed.
        #
        # Fetched HERE rather than during the scan, for the same reason the disk check sits
        # here: what matters is the state at the moment of acting, not minutes earlier.
        $expand_victims = {
            param($victims)
            $known = New-Object System.Collections.Generic.HashSet[string]
            foreach ($v in $victims) { $null = $known.Add($v.Id) }
            $extra = [System.Collections.Generic.List[object]]::new()
            # Level by level with FLAT queries, never Recursive=true. Measured on the stale
            # Royal Pains series after its season had just been recreated by the fetcher:
            #   ParentId=<series>&Recursive=true   ->  0 children
            #   ParentId=<series>                  ->  1 child, the virtual "Season 1"
            # The recursive form does not show a virtual season, so the walk would report
            # "nothing new" while the route rightly refused the parent for having children.
            # That is what made the second run give up on the series.
            # ...and by PATH, which is the only way to reach a generic Folder item. Measured
            # 2026-08-01 on a series whose twelve per-episode folders were blocking it:
            #   ParentId=<series>            flat / recursive / IncludeItemTypes=Folder -> 0
            #   Items?Ids=<blocker>                                                     -> 1
            #   JFLint/ItemsByPathDB?path=<series folder>            -> 13 (1 Series + 12)
            # The items exist and /Items hands them over by id, but NO ParentId-based query
            # returns them. So the two routes are complementary and both are needed: the
            # path route finds what has a path, the ParentId walk finds what has none.
            $hdr = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            foreach ($v in @($victims | Where-Object { $_.Path }))
            {
                $byPath = @()
                try
                {
                    $body = (Invoke-WebRequest -Uri "$ServerUrl/JFLint/ItemsByPathDB?path=$([uri]::EscapeDataString($v.Path))" -Headers $hdr -ErrorAction Stop).Content
                    $byPath = @($body | ConvertFrom-Json)
                }
                catch { continue }   # plugin absent or older: the ParentId walk still runs
                foreach ($k in $byPath)
                {
                    if (-not $known.Add([string]$k.Id)) { continue }
                    # This route names the field ItemType, not Type.
                    $extra.Add([pscustomobject]@{
                        Id = [string]$k.Id; Type = [string]$k.ItemType; Name = [string]$k.Name
                        Path = [string]$k.Path; WinPath = '' })
                }
            }

            # The paths the user actually approved. Anything the ParentId walk turns up that
            # sits OUTSIDE them belongs to a different release folder and is none of our
            # business - see the filter below.
            $approved = @($victims | Where-Object { $_.Path } | ForEach-Object { ([string]$_.Path).TrimEnd('/') })

            $queue = New-Object System.Collections.Generic.Queue[string]
            foreach ($v in @($victims | Where-Object { $_.Type -in @('Series', 'Season') })) { $queue.Enqueue($v.Id) }
            while ($queue.Count -gt 0)
            {
                $parentId = $queue.Dequeue()
                $kids = @()
                try { $kids = @((Invoke-RestMethod -Uri "$ServerUrl/Items?ParentId=$parentId&Fields=Path&Limit=100000" -Headers @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" } -ErrorAction Stop).Items) }
                catch { continue }   # unreachable: the 409 will catch what this misses
                foreach ($k in $kids)
                {
                    $kp = if ($k.PSObject.Properties['Path']) { [string]$k.Path } else { '' }
                    # A series split across several release folders is merged by provider
                    # id, and ParentId on ONE of those Series items answers for the WHOLE
                    # show. Measured 2026-08-01 on "Allein gegen die Zukunft", which lives
                    # in four folders: ParentId on the S02 item returned 106 items - all 90
                    # episodes of all four - while the S02 folder itself holds 24.
                    #
                    # So a walk from a dead folder would drag in items belonging to folders
                    # that are perfectly healthy. The disk gate would then block the whole
                    # removal, correctly but incomprehensibly. An item with a path outside
                    # what was approved is therefore dropped here.
                    #
                    # Path-LESS items are kept: they are the virtual entries this walk
                    # exists for, they have nothing on disk, and they hang off the approved
                    # parent by definition.
                    if ($kp)
                    {
                        $inside = $false
                        foreach ($a in $approved)
                        {
                            if ($kp.Equals($a, [StringComparison]::OrdinalIgnoreCase) -or
                                $kp.StartsWith($a + '/', [StringComparison]::OrdinalIgnoreCase)) { $inside = $true; break }
                        }
                        # The separator matters: without it "/x/Ring" would swallow "/x/Ring2".
                        if (-not $inside) { continue }
                    }
                    if (-not $known.Add([string]$k.Id)) { continue }
                    $extra.Add([pscustomobject]@{
                        Id = [string]$k.Id; Type = [string]$k.Type; Name = [string]$k.Name
                        Path = $kp
                        # No path means nothing on disk to protect, so the gate below skips
                        # it - correctly, there is no file that could have come back.
                        WinPath = '' })
                    # $known already stops a cycle from looping for ever.
                    if ([string]$k.Type -in @('Series', 'Season')) { $queue.Enqueue([string]$k.Id) }
                }
            }
            & $order_victims @($victims + $extra)
        }

        $do_events = {
            $frame = [System.Windows.Threading.DispatcherFrame]::new()
            $null = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
                [System.Windows.Threading.DispatcherPriority]::Background, [action]{ $frame.Continue = $false })
            [System.Windows.Threading.Dispatcher]::PushFrame($frame)
        }

        $confirm_remove = {
            param($victims, $blocked)
            $confirmXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStartupLocation="CenterOwner" ShowInTaskbar="False"
        Width="900" Height="520" MinWidth="500" MinHeight="300">
    <DockPanel x:Name="Root" Margin="12">
        <TextBlock x:Name="Intro" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8"/>
        <TextBlock x:Name="Route" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8"
                   Foreground="Gray"/>
        <TextBlock x:Name="Warn" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8"
                   Foreground="#FFB00020" FontWeight="Bold" Visibility="Collapsed"/>
        <DockPanel DockPanel.Dock="Bottom" Margin="0,10,0,0">
            <TextBlock x:Name="Progress" VerticalAlignment="Center" Foreground="Gray"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                <Button x:Name="Ok" Padding="14,4" Margin="0,0,8,0"/>
                <Button x:Name="Cancel" Padding="14,4" IsCancel="True"/>
            </StackPanel>
        </DockPanel>
        <DataGrid x:Name="List" AutoGenerateColumns="False" IsReadOnly="True" HeadersVisibility="Column"
                  CanUserAddRows="False" GridLinesVisibility="Horizontal">
            <DataGrid.Columns>
                <DataGridTextColumn x:Name="CType" Binding="{Binding Type}" Width="90"/>
                <DataGridTextColumn x:Name="CName" Binding="{Binding Name}" Width="240"/>
                <DataGridTextColumn x:Name="CPath" Binding="{Binding Path}" Width="*"/>
            </DataGrid.Columns>
        </DataGrid>
    </DockPanel>
</Window>
'@
            $cw = [System.Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new([xml]$confirmXaml))
            $cw.Owner = $window
            $cw.Title = $Lang.RemoveTitle
            # A Window does NOT inherit its owner's icon - without this it shows the WPF
            # default in the title bar and in Alt+Tab.
            if ($window.Icon) { $cw.Icon = $window.Icon }
            # Restore the size the user last left it at, and record it again on close.
            # RestoreBounds rather than Width/Height, for the same reason as the main
            # window: maximised or snapped, the latter two report the screen, not the size
            # to come back to.
            if ($script:remove_win.W -gt 0) { $cw.Width = $script:remove_win.W }
            if ($script:remove_win.H -gt 0) { $cw.Height = $script:remove_win.H }
            $cw.Add_Closing({
                $rb = $cw.RestoreBounds
                if ($rb.Width -gt 0 -and $rb.Height -gt 0)
                {
                    $script:remove_win.W = [math]::Round($rb.Width)
                    $script:remove_win.H = [math]::Round($rb.Height)
                }
            })
            # A separate Window is not a visual child of the zoomed panel, so it would sit at
            # 100 % while everything behind it is scaled. Same ScaleTransform, not a copy - a
            # Transform may have several parents, and nothing here is scaled twice.
            $cw.FindName('Root').LayoutTransform = $zoom
            $cw.FindName('Intro').Text = $Lang.RemoveIntro -f $victims.Count
            # Which route will be tried, said out loud: with the plugin the file CANNOT be
            # deleted, without it the disk check is the only thing standing in the way.
            # That is a real difference in what is being agreed to, so it belongs in the
            # window rather than only in the source.
            $cw.FindName('Route').Text = $Lang.RemoveRoute
            $cw.FindName('List').ItemsSource = @($victims)
            $cw.FindName('CType').Header = $Lang.ColType
            $cw.FindName('CName').Header = $Lang.ColName
            $cw.FindName('CPath').Header = $Lang.ColPath
            $ok = $cw.FindName('Ok')
            $ok.Content = $Lang.RemoveBtnOk
            $cw.FindName('Cancel').Content = $Lang.RemoveBtnCancel
            $progress = $cw.FindName('Progress')

            if ($blocked.Count -gt 0)
            {
                $w = $cw.FindName('Warn')
                $w.Text = ($Lang.RemoveWarnExists -f $blocked.Count) + [Environment]::NewLine + (($blocked | ForEach-Object { $_.WinPath }) -join [Environment]::NewLine)
                $w.Visibility = 'Visible'
                $ok.IsEnabled = $false
            }

            $script:remove_result = $null
            $ok.Add_Click({
                $ok.IsEnabled = $false
                $hdr = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
                $safe = 0; $stock = 0; $already = 0; $failed = 0; $grown = 0
                # Learned once, not per item: after the first 404 the plugin is known to be
                # absent, and re-asking 300 times would be 300 pointless round trips.
                $pluginAbsent = $false

                # Removing the real episodes MAKES JELLYFIN CREATE NEW ONES. Measured on
                # Royal Pains: the 13 files went, the season was then wholly without files,
                # and the Missing Episode Fetcher materialised 12 virtual episodes for the
                # TVDB entries - so the season could not be deleted, and the series could
                # not be deleted for having the season. Both refusals were correct.
                #
                # No list computed up front can survive that: the subtree grows while it is
                # being taken apart. So this runs in passes - delete what is known, ask the
                # refused items what they have below them NOW, repeat. It stops when nothing
                # is refused any more, or when a pass turns up nothing new (a genuine
                # failure rather than the race), or after three passes.
                #
                # Nothing outside the approved subtree can be pulled in: every added item is
                # a descendant of something refused, and the refused items are what the user
                # already agreed to remove.
                $handled = New-Object System.Collections.Generic.HashSet[string]
                $queue = @($victims)
                $total = $victims.Count
                $stillRefused = @()

                for ($pass = 1; $pass -le 3; $pass++)
                {
                $refused = [System.Collections.Generic.List[object]]::new()
                foreach ($v in $queue)
                {
                    if ($handled.Contains($v.Id)) { continue }
                    $progress.Text = $Lang.RemoveProgress -f ($handled.Count + 1), $total, $v.Name
                    & $do_events

                    # Stage 1: the JFLint route, which passes DeleteFileLocation = false and
                    # therefore CANNOT touch the file. Skipped once known to be absent.
                    $settled = $false      # this item needs no further route this pass
                    $wasRefused = $false   # ...but a 409 must stay open for the next one
                    if (-not $pluginAbsent)
                    {
                        try
                        {
                            $null = Invoke-WebRequest -Uri "$ServerUrl/JFLint/$script:remove_route/$($v.Id)" -Headers $hdr -Method Delete -ErrorAction Stop
                            $safe++; $settled = $true
                        }
                        catch
                        {
                            # Only HttpResponseException carries a status; a network-level
                            # failure has no .Response at all and reading it blind is a
                            # StrictMode error. Same shape as the scan routes.
                            $status = if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
                            # This is the whole point of the 410/404 split: 410 means the
                            # route ran and the item was not there, 404 means there is no
                            # such route. Without it both would read as "already gone" and
                            # a missing plugin would look like a clean removal.
                            if ($status -eq 410) { $already++; $settled = $true }
                            elseif ($status -eq 404) { $pluginAbsent = $true }
                            elseif ($status -eq 401 -or $status -eq 403) { throw }
                            elseif ($status -eq 409)
                            {
                                # Refused for still having children. NOT counted as failed
                                # here and NOT retried on the stock route - that one would
                                # accept it and delete the whole subtree as one batch, the
                                # #16120 case this refusal exists to prevent. It goes to the
                                # next pass instead, which asks what it has below it now.
                                $refused.Add($v)
                                $settled = $true; $wasRefused = $true
                            }
                            else
                            {
                                $failed++; $settled = $true
                                Write-JfLine 'err' "JFLint remove failed for $($v.Name): $($_.Exception.Message)"
                            }
                        }
                    }

                    # Stage 2: the stock route. It deletes the file as well - which is why
                    # nothing gets here unless every path was checked missing a moment ago.
                    if (-not $settled)
                    {
                        try
                        {
                            $null = Invoke-WebRequest -Uri "$ServerUrl/Items/$($v.Id)" -Headers $hdr -Method Delete -ErrorAction Stop
                            $stock++
                        }
                        catch
                        {
                            $status = if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
                            # Here 404 DOES mean "already gone": emptying a parent can make
                            # Jellyfin drop it by itself, and this route certainly exists.
                            if ($status -eq 404) { $already++ }
                            elseif ($status -eq 401 -or $status -eq 403) { throw }
                            else
                            {
                                $failed++
                                Write-JfLine 'err' "remove failed for $($v.Name): $($_.Exception.Message)"
                            }
                        }
                    }

                    # Everything except a 409 is finished with; a refused item stays open.
                    if (-not $wasRefused) { $null = $handled.Add($v.Id) }
                }

                if ($refused.Count -eq 0) { $stillRefused = @(); break }

                # Ask the refused items what hangs below them NOW. Anything new is a child
                # that appeared while this ran - the virtual episodes Jellyfin creates once
                # a season loses its files.
                $again = @(& $expand_victims $refused)
                $fresh = @($again | Where-Object { -not $handled.Contains($_.Id) -and $_.Id -notin @($refused | ForEach-Object { $_.Id }) })
                if ($fresh.Count -eq 0)
                {
                    # Refused, but nothing new below them - not the race, a real failure.
                    $stillRefused = @($refused)
                    break
                }
                $grown += $fresh.Count
                $total += $fresh.Count
                Write-JfLine 'info' "pass $pass`: $($refused.Count) refused, $($fresh.Count) new child item(s) appeared - retrying"
                $queue = $again
                $stillRefused = @($refused)
                }

                foreach ($r in $stillRefused)
                {
                    $failed++
                    Write-JfLine 'err' "still refused (409), gave up: $($r.Name)"
                }

                # $grown is reported per pass on the console rather than in the summary -
                # the status line already carries five numbers.
                $script:remove_result = @{ Safe = $safe; Stock = $stock; Already = $already; Failed = $failed }
                $cw.DialogResult = $true
            })
            $null = $cw.ShowDialog()
            $script:remove_result
        }

        # Shared by every tab that offers the removal. Written ONCE rather than per tab -
        # the alternative is the copy-paste that left the Setup tab without ellipsis, a
        # zoomed context menu and stored column widths, three separate times.
        #
        # $ScanKey names the scan to restart afterwards, because that is the only part that
        # differs between the tabs.
        $remove_rows = {
            param($sel, [string]$ScanKey)
            if ($sel.Count -eq 0) { Set-Status 'StSelectRow'; return }

            # Selecting a parent AND something below it would queue the same id twice; the
            # second call is a 404 and only looks like a failure. De-duplicated by id.
            $victims = [System.Collections.Generic.List[object]]::new()
            $seen = New-Object System.Collections.Generic.HashSet[string]
            foreach ($row in $sel)
            {
                foreach ($v in @($row.Victims)) { if ($seen.Add($v.Id)) { $victims.Add($v) } }
            }
            if ($victims.Count -eq 0) { Set-Status 'StSelectRow'; return }

            # What this is about, for the console. A removal is irreversible, so the log a
            # user pastes later has to say WHICH entry it was - the counts alone do not.
            $subject = if ($sel.Count -eq 1) { [string]$sel[0].Series }
                       else { '{0} +{1}' -f $sel[0].Series, ($sel.Count - 1) }

            # Pull in whatever else hangs below the folders - virtual seasons above all -
            # and put the whole list in child-before-parent order.
            Set-Status 'StRemoveChecking' @($subject)
            $victims = @(& $expand_victims $victims)

            # The gate. Checked NOW, not when the scan ran - the tab may be minutes old and
            # a restored folder must not be deleted off the disk by a stale row.
            $blocked = @($victims | Where-Object { $_.WinPath -and (Test-Path -LiteralPath $_.WinPath) })
            $result = & $confirm_remove $victims $blocked
            if ($null -eq $result) { Set-Status 'StRemoveCancelled'; return }

            # One array, not loose arguments - Set-Status takes [object[]]$Fmt. The split
            # between the two routes is reported rather than just the total: "removed" via
            # the stock route means the file was deleted too had it been there, and that is
            # worth seeing afterwards, not only guessing at.
            Set-Status 'StRemoveDone' @($subject, ($result.Safe + $result.Stock), $result.Safe, $result.Stock, $result.Already, $result.Failed)
            & $start_scans $ScanKey
        }

        $ctx_stale_remove = $window.FindName('Ctx_Stale_Remove')
        $ctx_stale_remove.Add_Click({
            & $remove_rows @($grid_stale.SelectedItems | Where-Object { $_ -and -not $_.IsPlaceholder }) 'Stale'
        })

        # The same action on the Dead-ends tab, but ONLY for the orphan rows: an entry whose
        # parent no longer exists is a database corpse with nothing on disk behind it. The
        # other two categories of that tab are the opposite - a folder full of videos that
        # Jellyfin read badly - and removing one of those would throw away a perfectly good
        # series. Hence the Removable flag set by the scan rather than a check here.
        $ctx_deadend_remove = $window.FindName('Ctx_DeadEnd_Remove')
        $ctx_deadend_remove.Add_Click({
            $sel = @($grid_deadend.SelectedItems | Where-Object { $_ -and -not $_.IsPlaceholder })
            $removable = @($sel | Where-Object { $_.PSObject.Properties['Removable'] -and $_.Removable })
            if ($sel.Count -gt 0 -and $removable.Count -eq 0) { Set-Status 'StRemoveNotOrphan'; return }
            & $remove_rows $removable 'Layout'
        })

        # Toolbar buttons act on the selected row of the ACTIVE tab. Tab 1 (missing
        # episodes) uses the season-based helpers; tabs 2 and 3 (files without a season /
        # orphaned extras) act on the file's real path, since those rows carry it directly.
        # This picks the selected row of whichever file-based tab is active.
        # On tab 4 either grid can hold the selection, so fall back to the lower ("OK") one.
        # Tab 6 must be named explicitly: without it the fall-through would hand back tab 2's
        # selection, and "open folder" would silently open something from a different tab.
        $file_tab_row = {
            switch (& $selected_tab_key)
            {
                'Extras'   { $grid_extras.SelectedItem }
                'Mismatch' { if ($grid_mismatch.SelectedItem) { $grid_mismatch.SelectedItem } else { $grid_mismatch_ok.SelectedItem } }
                'NoId'     { $grid_noid.SelectedItem }
                'Orphan'   { $grid_orphan.SelectedItem }
                'Unknown'  { $grid_unknown.SelectedItem }
            }
        }
        # Tab 6 rows carry a finished Windows path in Folder instead of a Jellyfin Path, so
        # they take the short way - no mapping, and a row from the lower group points at a
        # folder that is gone, which the status bar then says.
        $btn_open_folder.Add_Click({
            if ((& $selected_tab_key) -eq 'Orphan')
            {
                $row = $grid_orphan.SelectedItem
                if (-not $row -or $row.IsPlaceholder -or -not $row.Folder) { Set-Status 'StSelectFile'; return }
                Open-FolderOrParent $row.Folder
                return
            }
            $key = & $selected_tab_key; if ($key -in $file_tab_keys)
            {
                $row = & $file_tab_row
                if (-not $row) { Set-Status 'StSelectFile'; return }
                Open-FileFolder $row.Path
                return
            }
            # Anything that is neither a file tab nor Missing - the Setup tab today - has
            # nothing to do here; the status line would otherwise talk about episodes.
            if ($key -ne 'Missing') { Set-Status 'StNotOnThisTab'; return }
            Open-SeasonFolder $grid_missing.SelectedItem
        })
        $btn_copy_folder.Add_Click({
            if ((& $selected_tab_key) -eq 'Orphan')
            {
                $row = $grid_orphan.SelectedItem
                if (-not $row -or $row.IsPlaceholder -or -not $row.Folder) { Set-Status 'StSelectFile'; return }
                if (Set-Clipboard-Text $row.Folder) { Set-Status 'StCopiedFolder' $row.Folder }
                return
            }
            $key = & $selected_tab_key; if ($key -in $file_tab_keys)
            {
                $row = & $file_tab_row
                if (-not $row) { Set-Status 'StSelectFile'; return }
                $dir = if ($row.Path) { ConvertTo-LocalFolder $row.Path } else { $null }
                if ($dir -and (Set-Clipboard-Text $dir)) { Set-Status 'StCopiedFolder' $dir }
                elseif (-not $dir) { Set-Status 'StNoMappingForFile' }
                return
            }
            # Anything that is neither a file tab nor Missing - the Setup tab today - has
            # nothing to do here; the status line would otherwise talk about episodes.
            if ($key -ne 'Missing') { Set-Status 'StNotOnThisTab'; return }
            $dir = Resolve-SeasonFolder $grid_missing.SelectedItem
            if ($dir -and (Set-Clipboard-Text $dir)) { Set-Status 'StCopiedFolder' $dir }
        })
        $btn_open_url.Add_Click({
            $key = & $selected_tab_key; if ($key -in $file_tab_keys)
            {
                # Tab 3 rows are orphaned (no SeriesId), so this returns null there and
                # reports it - an unattached extra has no series page to open.
                $url = Get-UnknownSeriesUrl (& $file_tab_row)
                if ($url) { Set-Status 'StOpening' $url; $null = Start-Detached $url }
                else { Set-Status 'StNoSeriesPage' }
                return
            }
            # Anything that is neither a file tab nor Missing - the Setup tab today - has
            # nothing to do here; the status line would otherwise talk about episodes.
            if ($key -ne 'Missing') { Set-Status 'StNotOnThisTab'; return }
            $url = Get-SeasonUrl $grid_missing.SelectedItem
            if ($url) { Set-Status 'StOpening' $url; $null = Start-Detached $url }
            else { Set-Status 'StSelectEpisodeUrl' }
        })
        $btn_copy_url.Add_Click({
            $key = & $selected_tab_key; if ($key -in $file_tab_keys)
            {
                $url = Get-UnknownSeriesUrl (& $file_tab_row)
                if ($url -and (Set-Clipboard-Text $url)) { Set-Status 'StCopiedUrl' $url }
                elseif (-not $url) { Set-Status 'StNoSeriesPage' }
                return
            }
            # Anything that is neither a file tab nor Missing - the Setup tab today - has
            # nothing to do here; the status line would otherwise talk about episodes.
            if ($key -ne 'Missing') { Set-Status 'StNotOnThisTab'; return }
            $url = Get-SeasonUrl $grid_missing.SelectedItem
            if ($url -and (Set-Clipboard-Text $url)) { Set-Status 'StCopiedUrl' $url }
            elseif (-not $url) { Set-Status 'StSelectEpisodeUrl' }
        })
        # Everything always searches (a missing/virtual season has no local folder,
        # but you may still want to look it up). Series: the on-disk series name (from
        # any present season of the series, else the Jellyfin name). Season: the full
        # season folder name if it exists locally, else "<series> Sxx". On tab 2 both
        # use the file's own release folder (there is no season there).
        $btn_everything_series.Add_Click({
            $key = & $selected_tab_key; if ($key -in $file_tab_keys)
            {
                $row = & $file_tab_row
                if (-not $row) { Set-Status 'StSelectFile'; return }
                # Tab 3's row already carries the release folder in Series; tab 2 derives
                # it from the file's own folder.
                $rel = if ($key -eq 'Extras') { $row.Series } else { Get-UnknownReleaseFolder $row }
                Start-EverythingSearch $(if ($rel) { Get-SeriesSearchTerm $rel } else { $row.Series })
                return
            }
            # Every findings tab carries a series or movie name in Series - enough to search
            # for, and the reason these tabs used to answer "this action does not exist".
            # One branch for all of them rather than a case per tab: they share a row shape,
            # so a tab added later is covered without being listed anywhere.
            if ($key -in $finding_tab_keys)
            {
                $row = $script:tab_ui[$key].Grid.SelectedItem
                if (-not $row -or $row.IsPlaceholder) { Set-Status 'StSelectRow'; return }
                Start-EverythingSearch (Get-SeriesSearchTerm ([string]$row.Series))
                return
            }
            # Anything that is neither a file tab, a findings tab nor Missing - the Setup
            # tab today - has nothing to do here; the status line would otherwise talk
            # about episodes.
            if ($key -ne 'Missing') { Set-Status 'StNotOnThisTab'; return }
            $row = $grid_missing.SelectedItem
            if (-not $row) { Set-Status 'StSelectEpisode'; return }
            Start-EverythingSearch (Get-SeriesTerm $row (Get-PresentEpisodes $row.SeriesId))
        })
        $btn_everything_season.Add_Click({
            $key = & $selected_tab_key; if ($key -in $file_tab_keys)
            {
                $row = & $file_tab_row
                if (-not $row) { Set-Status 'StSelectFile'; return }
                $rel = if ($key -eq 'Extras') { $row.Series } else { Get-UnknownReleaseFolder $row }
                Start-EverythingSearch $(if ($rel) { $rel } else { $row.Series })
                return
            }
            # Findings rows point at a file or a folder, so the release folder is one
            # Split-Path away - which is the closest thing these tabs have to a "season".
            if ($key -in $finding_tab_keys)
            {
                $row = $script:tab_ui[$key].Grid.SelectedItem
                if (-not $row -or $row.IsPlaceholder) { Set-Status 'StSelectRow'; return }
                $folder = ConvertTo-LocalFolder ([string]$row.JellyfinFolder)
                if ($folder) { Start-EverythingSearch (Split-Path $folder -Leaf) }
                else { Start-EverythingSearch ([string]$row.Series) }
                return
            }
            # Anything that is neither a file tab, a findings tab nor Missing - the Setup
            # tab today - has nothing to do here; the status line would otherwise talk
            # about episodes.
            if ($key -ne 'Missing') { Set-Status 'StNotOnThisTab'; return }
            $row = $grid_missing.SelectedItem
            if (-not $row) { Set-Status 'StSelectEpisode'; return }
            $present = Get-PresentEpisodes $row.SeriesId
            $ep = $present | Where-Object { $_.ParentIndexNumber -eq $row.Season -and $_.Path } | Select-Object -First 1
            if ($ep -and ($dir = ConvertTo-LocalFolder $ep.Path)) { Start-EverythingSearch (Split-Path $dir -Leaf) }
            else { Start-EverythingSearch ('{0} S{1:D2}' -f (Get-SeriesTerm $row $present), [int]$row.Season) }
        })

        # Ctrl++ / Ctrl+- zoom the whole window (a ScaleTransform on the root layout),
        # Ctrl+0 resets. Both the main-row and numpad +/- keys are accepted; on some
        # keyboard layouts the "+" key reports as OemPlus, hence the pair.
        $window.Add_PreviewKeyDown({
            param($s, $e)
            if ([System.Windows.Input.Keyboard]::Modifiers -ne [System.Windows.Input.ModifierKeys]::Control) { return }
            switch ($e.Key) {
                { $_ -eq 'OemPlus'  -or $_ -eq 'Add' }      { Set-Zoom ([Math]::Round([Math]::Min(3.0, $zoom.ScaleX + 0.1), 2)); $e.Handled = $true }
                { $_ -eq 'OemMinus' -or $_ -eq 'Subtract' } { Set-Zoom ([Math]::Round([Math]::Max(0.5, $zoom.ScaleX - 0.1), 2)); $e.Handled = $true }
                { $_ -eq 'D0'       -or $_ -eq 'NumPad0' }  { Set-Zoom 1.0; $e.Handled = $true }
            }
        })

        # Ctrl + mouse wheel zooms too (layout-independent, unlike the "+" key).
        $window.Add_PreviewMouseWheel({
            param($s, $e)
            if ([System.Windows.Input.Keyboard]::Modifiers -ne [System.Windows.Input.ModifierKeys]::Control) { return }
            $step = if ($e.Delta -gt 0) { 0.1 } else { -0.1 }
            $new  = [Math]::Round([Math]::Min(3.0, [Math]::Max(0.5, $zoom.ScaleX + $step)), 2)
            Set-Zoom $new; $e.Handled = $true
        })

        # Persist window position, size and zoom on close. RestoreBounds gives the
        # normal (non-maximized) rect in every state, so it is used uniformly; the
        # maximized flag is stored so a maximized window comes back maximized.
        if ($StatePath)
        {
            # One entry per column, keyed by its binding path so a later change to the column
            # set cannot shift the values onto the wrong columns (see the restore block).
            # Star columns are stored as 0 so they keep stretching with the window instead of
            # being frozen; absolute columns are stored as their pixel width.
            $col_widths = {
                param($g)
                $o = [ordered]@{}
                $inv = [System.Globalization.CultureInfo]::InvariantCulture
                foreach ($c in $g.Columns)
                {
                    # A plain pixel count as text, formatted INVARIANT so the file means the
                    # same on any machine - ToString() without a culture writes a German
                    # decimal comma, and an Arabic-Indic digit under ar-SA.
                    # Every column is fixed now, so Width.Value is always a pixel count. Read
                    # Width.Value and NOT ActualWidth: ActualWidth is only computed once the
                    # grid has been laid out, so a tab never opened in this session would
                    # report its MinWidth and overwrite the stored width with the minimum.
                    $o[[string]$c.Binding.Path.Path] = [math]::Round($c.Width.Value).ToString($inv)
                }
                [PSCustomObject]$o
            }
            $window.Add_Closing({
                param($s, $e)
                try
                {
                    $rb = $window.RestoreBounds
                    $st = [PSCustomObject]@{
                        Left      = [math]::Round($rb.Left)
                        Top       = [math]::Round($rb.Top)
                        Width     = [math]::Round($rb.Width)
                        Height    = [math]::Round($rb.Height)
                        Zoom      = $zoom.ScaleX
                        Maximized = ($window.WindowState -eq 'Maximized')
                        # The "Remove from Jellyfin" window, which has no state of its own.
                        Remove_Width  = $script:remove_win.W
                        Remove_Height = $script:remove_win.H
                        # Tab 4 splitter: the two rows' star weights (ratio, not pixels).
                        Split_Mismatch_Top    = $row_mismatch_top.Height.Value
                        Split_Mismatch_Bottom = $row_mismatch_bottom.Height.Value
                        # Column widths per grid. Dragging a column header turns that column's
                        # Width into an absolute length, so only those are stored (as pixels);
                        # untouched star columns are written as 0 and keep stretching with the
                        # window instead of being frozen at their current size.
                        # Read Width.Value, NOT ActualWidth: ActualWidth is only computed once the
                        # grid has actually been laid out, so a tab never opened in this session
                        # would report its MinWidth and overwrite the stored widths with the
                        # minimums. Width.Value is set directly by dragging a column header and is
                        # correct whether or not the tab was ever shown.
                        # Derived from $script:grids_by_name, not written out by hand. The
                        # hand-written version had grown stale: Grid7 was missing entirely,
                        # so the Setup tab's widths were never saved at all.
                        Columns      = $(
                            $o = [ordered]@{}
                            foreach ($pair in $script:grids_by_name) { $o[$pair[0]] = & $col_widths $pair[1] }
                            [PSCustomObject]$o
                        )
                    }
                    # Depth 5: state -> Columns -> one grid -> one column -> its width.
                    $st | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $StatePath -Encoding UTF8
                }
                catch
                {
                    # Closing must never fail because of this, but a state file that cannot be
                    # written is worth knowing about - otherwise the window silently forgets
                    # its size and nobody finds out why.
                    $line = "Window state not saved ({0}): {1}" -f (Split-Path $StatePath -Leaf), $_.Exception.Message
                    Write-JfLine 'warn' $line
                }
            })
        }

        # ---- Background load for ALL six tabs ----
        # Every list needs a full scan with no server-side filter, so each runs in its own
        # runspace and the window opens immediately. They are INDEPENDENT: the extras scan
        # (Video items) is tiny and returns almost at once, while the episode scan (every
        # episode) takes longer - so each tab shows its own progress and binds as soon as
        # its own scan returns. One DispatcherTimer polls them all, and the very same code
        # path serves the initial load, "Aktualisieren" and "Tab aktualisieren".

        # Tab 1: the missing episodes. Progress is reported through $State only - a
        # background runspace has no console, so no Write-Progress/Write-Host here, and no
        # "exit" either: that would kill the runspace and leave the tab stuck on "loading…".
        $scanMissingScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $IncludeSpecials, $Lang)
            Set-StrictMode -Version Latest
            # A StrictMode violation is a NON-terminating error by default: inside a
            # Where-Object it drops that one row and the scan carries on, so the tab ends
            # up short and nothing looks broken. Measured: tab 5 returned 103 of 154 rows
            # that way. 'Stop' makes it kill the scan instead - loud beats quietly wrong.
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }

            # Total episodes per series (present + missing) for the "<missing> / <total>"
            # group headers. This does NOT depend on the episode query, so it runs in its own
            # runspace CONCURRENTLY with the paging loop below instead of adding its ~0.7 s
            # after it. Failure is non-fatal: headers then show the missing count alone.
            $seriesTotalsScript = {
                param($ServerUrl, $ApiKey, $UserId)
                $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
                $url = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Series&Fields=RecursiveItemCount&EnableImages=false"
                if ($UserId) { $url += "&userId=$UserId" }
                try { @((Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 60 -ErrorAction Stop).Items) } catch { @() }
            }
            $stRs = [runspacefactory]::CreateRunspace(); $stRs.ApartmentState = 'MTA'; $stRs.Open()
            $stPs = [powershell]::Create(); $stPs.Runspace = $stRs
            $null = $stPs.AddScript($seriesTotalsScript).AddArgument($ServerUrl).AddArgument($ApiKey).AddArgument($UserId)
            $stHandle = $stPs.BeginInvoke()

            $base = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Episode&IsMissing=true" +
                    '&Fields=PremiereDate,SeriesId,SeasonId&SortBy=SeriesSortName,ParentIndexNumber,IndexNumber&SortOrder=Ascending'
            if ($UserId) { $base += "&userId=$UserId" }
            $pageSize = 500; $startIndex = 0; $total = $null
            $items = [System.Collections.Generic.List[object]]::new()
            do
            {
                try { $resp = Invoke-RestMethod -Uri "$base&StartIndex=$startIndex&Limit=$pageSize" -Headers $headers -ErrorAction Stop }
                catch { break }
                if ($null -eq $total) { $total = [int]$resp.TotalRecordCount; $State.Total = $total }
                foreach ($it in @($resp.Items)) { $items.Add($it) }
                $startIndex = $items.Count
                $State.Done = $items.Count
            }
            while ($items.Count -lt $total -and @($resp.Items).Count -gt 0)

            # Past 100 % the percentage would just sit there, so report the remaining phases
            # by name instead - the tab header shows whichever of the two is set.
            $State.Phase = $Lang.PhaseFilter
            # Jellyfin OMITS a property instead of sending it as null. Under StrictMode every
            # later $item.Foo would therefore be an error for exactly those items that lack
            # it - and in a Where-Object that error silently drops the row, which is the worst
            # kind of wrong: fewer results, nothing visibly broken. Fill the fields this scan
            # reads, once, so the rest of the code can keep reading them plainly.
            $needed = 'ParentIndexNumber', 'IndexNumber', 'PremiereDate', 'SeriesName', 'SeriesId', 'SeasonId', 'Name'
            $items = @($items | ForEach-Object {
                foreach ($f in $needed) { if (-not $_.PSObject.Properties[$f]) { $_ | Add-Member -NotePropertyName $f -NotePropertyValue $null } }
                $_
            })
            # Specials (season 0) only when asked for, and only episodes that have actually
            # aired: despite IsMissing=true Jellyfin still returns future-dated episodes and
            # some with no date at all (TBA). You cannot obtain those yet.
            if (-not $IncludeSpecials) { $items = @($items | Where-Object { $_.ParentIndexNumber -ne 0 }) }
            # ToLocalTime, and it is not decoration. ConvertFrom-Json turns the ISO string
            # into a [DateTime] with Kind=Utc, so reading the date off it gives the UTC day -
            # and Jellyfin stores a premiere as MIDNIGHT LOCAL of the air date, which lands
            # at 22:00Z in summer and 23:00Z in winter. Measured over the whole payload:
            # 2,281 values at 22:00Z, 2,229 at 23:00Z, not one at 00:00Z. So the UTC day is
            # the day BEFORE the episode aired, every time.
            # It matters here as well as in the display: without it, an episode airing
            # tomorrow reads as having aired today and is listed as obtainable.
            $today = (Get-Date).Date
            $items = @($items | Where-Object { $_.PremiereDate -and ([datetime]$_.PremiereDate).ToLocalTime().Date -le $today })

            $missBySeries = @{}; $missByKey = @{}
            $totalBySeries = @{}
            $totalByKey    = @{}   # intentionally empty: per-season totals are too slow here
            foreach ($it in $items)
            {
                $n = $it.SeriesName
                $k = "$n|$([int]$it.ParentIndexNumber)"
                $missBySeries[$n] = [int]$missBySeries[$n] + 1
                $missByKey[$k]    = [int]$missByKey[$k] + 1
            }

            # Collect the series totals started at the top - by now they are usually already in.
            $State.Phase = $Lang.PhaseTotals
            $seriesItems = @()
            try { $seriesItems = @($stPs.EndInvoke($stHandle)) } catch { }
            try { $stPs.Dispose(); $stRs.Close() } catch { }
            $presentBySeries = @{}
            foreach ($s in $seriesItems)
            {
                $sn = if ($s.PSObject.Properties['Name']) { $s.Name } else { $null }
                $rc = if ($s.PSObject.Properties['RecursiveItemCount']) { $s.RecursiveItemCount } else { 0 }
                if ($null -eq $sn) { continue }
                $presentBySeries[$sn] = [int]$presentBySeries[$sn] + [int]$rc
            }
            foreach ($n in $missBySeries.Keys) { $totalBySeries[$n] = [int]$presentBySeries[$n] + [int]$missBySeries[$n] }

            $State.Phase = $Lang.PhaseRows
            # Local copy of Format-MissingCount: file-level functions do not exist in here.
            $fmt = { param($missing, $tot) if ($null -ne $tot -and [int]$tot -gt 0) { "$missing / $([int]$tot)" } else { "$missing" } }
            @($items | ForEach-Object {
                $seasonNo = if ($null -ne $_.ParentIndexNumber) { [int]$_.ParentIndexNumber } else { 0 }
                $epNo     = if ($null -ne $_.IndexNumber) { [int]$_.IndexNumber } else { $null }
                $epLabel  = if ($null -ne $epNo) { '{0:D2}' -f $epNo } else { '??' }
                $sName    = $_.SeriesName
                [pscustomobject]@{
                    Series      = $sName
                    SeriesId    = $_.SeriesId
                    SeasonId    = $_.SeasonId
                    Season      = $seasonNo
                    Episode     = $epNo
                    Code        = 'S{0:D2}E{1}' -f $seasonNo, $epLabel
                    Title       = $_.Name
                    # ToLocalTime: the stored value is midnight LOCAL of the air date, so the
                    # UTC day it parses to is one too early. See the filter above.
                    Aired       = if ($_.PremiereDate) { ([datetime]$_.PremiereDate).ToLocalTime().ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture) } else { '' }
                    # Group headers carry the counts: the view groups by these label strings.
                    SeriesLabel = $Lang.GroupMissing -f $sName, (& $fmt $missBySeries[$sName] $totalBySeries[$sName])
                    SeasonLabel = $Lang.GroupSeason -f $seasonNo, (& $fmt $missByKey["$sName|$seasonNo"] $totalByKey["$sName|$seasonNo"])
                    # Series-level numbers the sort bar orders the series groups by. Same on
                    # every row of a series, so a primary sort on them keeps each series
                    # contiguous (the tree stays intact) and only reorders series.
                    SeriesMissing = [int]$missBySeries[$sName]
                    SeriesTotal   = if ($null -ne $totalBySeries[$sName]) { [int]$totalBySeries[$sName] } else { [int]$missBySeries[$sName] }
                }
            })
        }

        # Tab 2: present episodes Jellyfin could not assign a season to (null season).
        $scanEpisodesScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            # A StrictMode violation is a NON-terminating error by default: inside a
            # Where-Object it drops that one row and the scan carries on, so the tab ends
            # up short and nothing looks broken. Measured: tab 5 returned 103 of 154 rows
            # that way. 'Stop' makes it kill the scan instead - loud beats quietly wrong.
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            $State.WarnKey = $null   # which fallback had to be taken, for the warning line
            $State.WarnArg = $null

            # The JFLint plugin answers this question on the server. Three stages, fastest
            # first, measured 2026-07-29 against 30,077 episodes - all three returned the
            # same six ids, compared item by item and not merely counted:
            #   1. /JFLint/EpisodesWithoutSeasonDB    28 ms  - straight from the database
            #   2. /JFLint/EpisodesWithoutSeason     2.9 s   - via ILibraryManager
            #   3. fetch everything and filter here   ~47 s  - works on any server
            # Stage 2 is not redundant: the database route is no promised plugin contract,
            # so a future Jellyfin schema change can take it away while stage 2 keeps
            # working. Stage 3 covers a server where the plugin is absent or disabled.
            $unknown = $null
            foreach ($route in 'EpisodesWithoutSeasonDB', 'EpisodesWithoutSeason')
            {
                try
                {
                    # Invoke-WebRequest and not Invoke-RestMethod: the latter hands the whole
                    # array to the pipeline as ONE Object[], so @(...) wraps it a second time
                    # and Count comes out 1 instead of 6. Measured.
                    $body = (Invoke-WebRequest -Uri "$ServerUrl/JFLint/$route" -Headers $headers).Content
                    # 200 with [] means the library is clean. That is an answer, not a
                    # failure - falling through here would cost 47 s to learn the same thing.
                    $unknown = @($body | ConvertFrom-Json)
                    break
                }
                catch
                {
                    # Only HttpResponseException carries a status code; a network-level
                    # failure is an HttpRequestException with no .Response at all, and
                    # reading it blind is a StrictMode error. Measured, both shapes.
                    $status = if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
                    # A rejected key must NOT quietly drop the run onto the slowest path:
                    # the tool would then look merely slow instead of misconfigured.
                    if ($status -eq 401 -or $status -eq 403) { throw }
                    $State.WarnKey = if ($route -eq 'EpisodesWithoutSeasonDB') { 'TabUnknownWarnLib' } else { 'TabUnknownWarnSlow' }
                    $State.WarnArg = if ($status) { "HTTP $status" } else { $_.Exception.GetType().Name }
                }
            }

            if ($null -eq $unknown)
            {
                $url = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Episode&IsMissing=false&Fields=ParentIndexNumber,IndexNumber,Path,SeriesId,SeriesName&EnableImages=false"
                if ($UserId) { $url += "&userId=$UserId" }
                # Without the plugin this is the slowest tab of the six, for a plain reason:
                # what it looks for - episodes with NO ParentIndexNumber - cannot be asked for
                # server-side, so every episode in the library has to come across. Measured
                # against 25,440 episodes: 26 requests at 1000 took 46.9 s, 6 at 5000 took
                # 38.0 s, 2 at 20000 took 35.0 s. So ~12 s of it is round trips and ~35 s is
                # the server building the items - only the first part is ours to save. 5000
                # takes most of that saving while still moving the percentage five times;
                # 20000 would buy 3 s more and leave the tab at 0 % for half a minute.
                $pageSize = 5000; $startIndex = 0; $total = $null
                $items = [System.Collections.Generic.List[object]]::new()
                do
                {
                    try { $resp = Invoke-RestMethod -Uri "$url&StartIndex=$startIndex&Limit=$pageSize" -Headers $headers -ErrorAction Stop }
                    catch { break }
                    if ($null -eq $total) { $total = [int]$resp.TotalRecordCount; $State.Total = $total }
                    foreach ($it in @($resp.Items)) { $items.Add($it) }
                    $startIndex = $items.Count
                    $State.Done = $items.Count   # progress for the tab header (thread-safe)
                }
                while ($items.Count -lt $total -and @($resp.Items).Count -gt 0)

                # Same reason as in the missing-episodes scan: a property Jellyfin left out is
                # an error under StrictMode, and inside a Where-Object that quietly drops the
                # row. Here it would drop exactly the rows this tab is about.
                $items = @($items | ForEach-Object {
                    if (-not $_.PSObject.Properties['ParentIndexNumber']) { $_ | Add-Member -NotePropertyName ParentIndexNumber -NotePropertyValue $null }
                    $_
                })
                $unknown = @($items | Where-Object { $null -eq $_.ParentIndexNumber })
            }
            else
            {
                # At 28 ms the progress bar is only flicker; one number keeps the header sane.
                $State.Total = $unknown.Count
                $State.Done = $unknown.Count
            }

            # Both routes leave fields out rather than send them as null - the plugin because
            # Jellyfin's serializer skips nulls, /Items for the same reason. Measured on the
            # plugin's six hits: five of them carry no IndexNumber at all. Reading it under
            # StrictMode would kill the scan, so fill the gaps once, for either route.
            $needed = 'IndexNumber', 'Path', 'SeriesId', 'SeriesName', 'Name'
            $unknown = @($unknown | ForEach-Object {
                foreach ($f in $needed) { if (-not $_.PSObject.Properties[$f]) { $_ | Add-Member -NotePropertyName $f -NotePropertyValue $null } }
                $_
            })
            $countBySeries = @{}
            foreach ($u in $unknown) { $countBySeries[$u.SeriesName] = [int]$countBySeries[$u.SeriesName] + 1 }
            @($unknown | ForEach-Object {
                $sName = $_.SeriesName
                $epNo  = if ($null -ne $_.IndexNumber) { [int]$_.IndexNumber } else { $null }
                [pscustomobject]@{
                    Series       = $sName
                    SeriesId     = $_.SeriesId
                    EpisodeLabel = if ($null -ne $epNo) { 'E{0:D2}' -f $epNo } else { '—' }
                    EpisodeNo    = if ($null -ne $epNo) { $epNo } else { [int]::MaxValue }
                    Title        = $_.Name
                    File         = if ($_.Path) { Split-Path $_.Path -Leaf } else { '' }
                    Path         = $_.Path
                    SeriesCount  = [int]$countBySeries[$sName]
                    SeriesLabel  = $Lang.GroupFiles -f $sName, $countBySeries[$sName]
                }
            } | Sort-Object Series, EpisodeNo)
        }

        # Tab 3: extra/special-feature videos that never got attached to a series (no
        # SeriesId). The library returns each twice, so de-duplicate by path. Only real
        # extras are shown: the ExtraType must be set (an empty ExtraType is a plain
        # standalone video, e.g. a home video in a "homevideos" library, not an orphaned
        # extra) and theme videos are excluded. Rows are grouped by the release folder.
        $scanExtrasScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            # A StrictMode violation is a NON-terminating error by default: inside a
            # Where-Object it drops that one row and the scan carries on, so the tab ends
            # up short and nothing looks broken. Measured: tab 5 returned 103 of 154 rows
            # that way. 'Stop' makes it kill the scan instead - loud beats quietly wrong.
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            $url = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Video&Fields=Path,ExtraType,SeriesId&EnableImages=false"
            if ($UserId) { $url += "&userId=$UserId" }
            $pageSize = 1000; $startIndex = 0; $total = $null
            $items = [System.Collections.Generic.List[object]]::new()
            do
            {
                try { $resp = Invoke-RestMethod -Uri "$url&StartIndex=$startIndex&Limit=$pageSize" -Headers $headers -ErrorAction Stop }
                catch { break }
                if ($null -eq $total) { $total = [int]$resp.TotalRecordCount; $State.Total = $total }
                foreach ($it in @($resp.Items)) { $items.Add($it) }
                $startIndex = $items.Count
                $State.Done = $items.Count
            }
            while ($items.Count -lt $total -and @($resp.Items).Count -gt 0)

            $folderOf = {
                param($p)
                if (-not $p) { return '(unbekannt)' }
                $parts = @($p -split '[\\/]' | Where-Object { $_ -ne '' })
                if ($parts.Count -ge 3) { $parts[$parts.Count - 3] }
                elseif ($parts.Count -ge 2) { $parts[$parts.Count - 2] }
                else { $p }
            }
            # A property Jellyfin left out is an error under StrictMode, and in the filter
            # below that would drop the row instead of treating it as "not set" - which is
            # precisely what an empty SeriesId means here.
            $needed = 'SeriesId', 'ExtraType', 'Path', 'Name'
            $items = @($items | ForEach-Object {
                foreach ($f in $needed) { if (-not $_.PSObject.Properties[$f]) { $_ | Add-Member -NotePropertyName $f -NotePropertyValue $null } }
                $_
            })
            $candidates = @($items |
                Where-Object { [string]::IsNullOrEmpty($_.SeriesId) -and -not [string]::IsNullOrEmpty($_.ExtraType) -and $_.ExtraType -ne 'ThemeVideo' } |
                Group-Object Path | ForEach-Object { $_.Group[0] })

            # A candidate with an empty SeriesId can still be a real, attached special
            # feature: when a series is split across folders the merge de-attaches it, so it
            # leaks into the flat query above, yet it is still owned by a series/movie and
            # listed in that owner's /SpecialFeatures. Those are NOT orphaned - drop them.
            # Only pay for this when candidates exist. Owners are queried WITHOUT a userId so
            # the ungrouped, non-survivor folder items (which actually hold the extras) are
            # included; each candidate's owner is found by longest path prefix, then its
            # special-feature IDs are checked. Truly loose extras (no owning folder, or a
            # folder that doesn't list them) stay in the result.
            $extras = $candidates
            if ($candidates.Count -gt 0)
            {
                $owners = @()
                try {
                    # collapseBoxSetItems=false, mirroring OrphanedExtrasScan. Without it a
                    # user-less query that includes movies gets 204 collection folders in
                    # place of 678 films - and an owner that never arrives cannot claim its
                    # extra, so the extra is reported as orphaned when it is not.
                    $owners = @((Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Series,Movie&Fields=Path&EnableImages=false&Limit=100000&collapseBoxSetItems=false" -Headers $headers -ErrorAction Stop).Items | Where-Object { $_.Path })
                } catch { }
                $sfCache  = @{}
                $attached = [System.Collections.Generic.HashSet[string]]::new()
                foreach ($cand in $candidates)
                {
                    if (-not $cand.Path) { continue }
                    $owner = $owners |
                        Where-Object { $cand.Path.StartsWith(($_.Path.TrimEnd('/','\') + '/')) -or $cand.Path.StartsWith(($_.Path.TrimEnd('/','\') + '\')) } |
                        Sort-Object { $_.Path.Length } -Descending | Select-Object -First 1
                    if (-not $owner) { continue }
                    if (-not $sfCache.ContainsKey($owner.Id))
                    {
                        $ids = [System.Collections.Generic.HashSet[string]]::new()
                        try {
                            $sfUrl = if ($UserId) { "$ServerUrl/Users/$UserId/Items/$($owner.Id)/SpecialFeatures" } else { "$ServerUrl/Items/$($owner.Id)/SpecialFeatures" }
                            foreach ($sf in @(Invoke-RestMethod -Uri $sfUrl -Headers $headers -ErrorAction Stop)) { [void]$ids.Add("$($sf.Id)") }
                        } catch { }
                        $sfCache[$owner.Id] = $ids
                    }
                    if ($sfCache[$owner.Id].Contains("$($cand.Id)")) { [void]$attached.Add("$($cand.Id)") }
                }
                $extras = @($candidates | Where-Object { -not $attached.Contains("$($_.Id)") })
            }
            $countByFolder = @{}
            foreach ($x in $extras) { $f = & $folderOf $x.Path; $countByFolder[$f] = [int]$countByFolder[$f] + 1 }
            @($extras | ForEach-Object {
                $f = & $folderOf $_.Path
                [pscustomobject]@{
                    Series      = $f
                    ExtraType   = "$($_.ExtraType)"
                    Title       = $_.Name
                    File        = if ($_.Path) { Split-Path $_.Path -Leaf } else { '' }
                    Path        = $_.Path
                    SeriesCount = [int]$countByFolder[$f]
                    SeriesLabel = $Lang.GroupFiles -f $f, $countByFolder[$f]
                }
            } | Sort-Object Series, File)
        }

        # Tab 4: items whose on-disk folder name doesn't match the recognized (Jellyfin)
        # name - a cheap signal for mis-identification (wrong provider match). Two bulk
        # queries over Series+Movie: the PRIMARY one is NOT user-scoped (deliberately
        # aggressive - it also surfaces non-survivor folders of merged series and items
        # whose flat DTO is still stale after an in-place fix, i.e. "more broken data").
        # A second, user-scoped query builds an id -> UI-name map shown in its own column,
        # so you can tell a genuinely wrong item from one that is already fixed (UI name
        # matches the folder) but not yet re-cached in the flat list. Flagging uses the
        # flat name. For each item the folder leaf's title part (everything before the
        # year/Sxx token) is tokenised and compared to the flat Jellyfin name via Jaccard
        # overlap on content words; everything BELOW the threshold is listed, worst first.
        $scanMismatchScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            # A StrictMode violation is a NON-terminating error by default: inside a
            # Where-Object it drops that one row and the scan carries on, so the tab ends
            # up short and nothing looks broken. Measured: tab 5 returned 103 of 154 rows
            # that way. 'Stop' makes it kill the scan instead - loud beats quietly wrong.
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            $MismatchThreshold = 0.5   # list a row when < 50 % of the title words overlap

            # Words that carry no identity: articles/prepositions (en/de/es/fr/it) and
            # common scene-release tags. Dropped from both sides before comparing.
            $stop = @{}
            foreach ($w in @(
                'the','a','an','of','and','or','to','in','on','at','for',
                'der','die','das','ein','eine','und','von','im','zu','den','dem',
                'le','la','les','el','los','las','il','lo',
                'german','english','dubbed','uncut','remastered','ws','complete','anime',
                'dl','ml','dvdrip','bdrip','bluray','webrip','web','hdtv','hdrip','dvd',
                'x264','x265','h264','h265','hevc','avc','ac3','ac3d','aac','dts','dtsd','dd','ddp','eac3',
                '720p','1080p','2160p','480p','uhd','hd','sd','nf','repack','proper','internal','extended'
            )) { $stop[$w] = $true }

            # Lower-case, transliterate German umlauts (so "Auslöschung" == "Ausloeschung"),
            # split on separators, drop stop words / pure numbers / single letters.
            $tokenize = {
                param($text)
                if ([string]::IsNullOrWhiteSpace($text)) { return @() }
                $t = $text.ToLowerInvariant() -replace 'ä','ae' -replace 'ö','oe' -replace 'ü','ue' -replace 'ß','ss'
                # Strip any remaining diacritics (é->e, à->a, …) so an accent can't split a
                # token; German umlauts are already transliterated above (ü->ue, not u).
                # FormD splits an accented letter into letter + combining mark, and \p{Mn}
                # (Mark, nonspacing) then matches exactly those marks. Done in ONE regex over
                # the whole string on purpose: walking the characters in PowerShell instead
                # costs 10x. Measured over 4,000 titles - 582 ms character by character
                # against 56 ms like this, byte-identical output. A StringBuilder loop is no
                # help (485 ms): the cost is the per-character PowerShell loop itself, not
                # the pipeline around it.
                $t = [regex]::Replace($t.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}+', '')
                # Then ae/oe/ue fold to the bare vowel on both sides, so the third spelling of an
                # umlaut - dropped altogether, as an English provider name writes it ("Ragnarok"
                # against the folder "Ragnaroek") - agrees too. Same as the C# FoldVowels.
                $t = $t -creplace 'ae', 'a' -creplace 'oe', 'o' -creplace 'ue', 'u'
                $t = $t -replace '[._\-]', ' ' -replace '[^a-z0-9 ]', ' '
                @($t -split '\s+' | Where-Object { $_.Length -ge 2 -and -not $stop[$_] -and $_ -notmatch '^\d+$' })
            }
            # Folder title = leaf name up to the first year or Sxx / SxxExx token.
            $folderTitle = {
                param($leaf)
                if ($leaf -match '^(.+?)[.\s_-]+((?:19|20)\d{2}|[Ss]\d{1,2}(?:[Ee]\d+)?)(?=[.\s_-]|$)') { $matches[1] } else { $leaf }
            }
            # Jaccard overlap of two token lists (|intersection| / |union|); -1 if either is empty.
            $jaccard = {
                param($aTok, $bTok)
                if ($aTok.Count -eq 0 -or $bTok.Count -eq 0) { return -1 }
                # HashSet rather than two Select-Object -Unique pipelines: same numbers
                # (verified), 1.35x faster - which matters because after the tokenize fix
                # this is the biggest remaining item in the scan. Case-insensitive to match
                # what the hashtable did before; the tokens are lower-cased anyway.
                $cmp   = [StringComparer]::OrdinalIgnoreCase
                $inter = [System.Collections.Generic.HashSet[string]]::new([string[]]$aTok, $cmp)
                $union = [System.Collections.Generic.HashSet[string]]::new([string[]]$aTok, $cmp)
                $inter.IntersectWith([string[]]$bTok)
                $union.UnionWith([string[]]$bTok)
                if ($union.Count -gt 0) { $inter.Count / $union.Count } else { 0 }
            }
            # Space-insensitive form of a title: lower-cased, umlauts/diacritics folded,
            # every non-alphanumeric removed ("Dragon Ball Z" -> "dragonballz"). Used for a
            # substring safety net so word-splitting differences don't look like a mismatch.
            $squish = {
                param($text)
                if ([string]::IsNullOrWhiteSpace($text)) { return '' }
                $s = $text.ToLowerInvariant() -replace 'ä','ae' -replace 'ö','oe' -replace 'ü','ue' -replace 'ß','ss'
                $s = [regex]::Replace($s.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}+', '')   # see $tokenize
                $s = $s -creplace 'ae', 'a' -creplace 'oe', 'o' -creplace 'ue', 'u'                   # see $tokenize
                $s -replace '[^a-z0-9]', ''
            }
            # True when the shorter of the two squished titles (>= 5 chars) is a substring of
            # the longer - i.e. the same title written differently ("Dragonball" / "Dragon Ball").
            $substringMatch = {
                param($a, $b)
                if ($a.Length -lt 5 -or $b.Length -lt 5) { return $false }
                if ($a.Length -ge $b.Length) { $a.Contains($b) } else { $b.Contains($a) }
            }

            # Series without a user context, movies WITH one - on Jellyfin 12 the two cannot
            # share a query, because dropping the user pulls them in opposite directions.
            # Measured server-wide 2026-09-20: Series 1674 either way, but Movie 1667 without
            # a user against 2345 with. The 678 missing films are replaced by 204 BoxSet
            # folders whose Path points into Jellyfin's own data directory, so every one of
            # them would land here as a folder that disagrees with its name.
            # /Items/Counts settles which is true: MovieCount 2345, SeriesCount 1674 - and
            # only the split matches BOTH. A user on the series half would not: it collapses
            # them to 533 and hides exactly the SPLIT across release folders that comparing a
            # folder against a name is about.
            #
            # The C# half was split for this on 2026-09-10 (05e9efc) and this one was not, so
            # check-csharp-batch reported 61 rows against 72 for ten days.
            $fetch = {
                param($type, $user)
                $q = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=$type" +
                     "&Fields=Path,OriginalTitle&EnableImages=false&Limit=100000"
                if ($user) { $q += "&userId=$user" }
                # Assigned before @(): Invoke-RestMethod hands a JSON array along as ONE
                # object, so the wrapper would wrap it a second time instead of unwrapping -
                # .Count 1 over hundreds of rows, and every guard on "> 0" stays green.
                $r = Invoke-RestMethod -Uri $q -Headers $headers -ErrorAction Stop
                @($r.Items)
            }
            $items = @()
            try {
                $items = @(@(& $fetch 'Series' $null) + @(& $fetch 'Movie' $UserId) |
                    Where-Object { $_.Path -and $_.Name })
            } catch { }
            # id -> user-scoped (UI) name, for the comparison column. Merged series collapse
            # under a userId, so only survivors/movies get an entry; others stay blank.
            # This costs 1.17 s, five times the unscoped query, and in a library where
            # nothing is mid-repair it shows nothing new: measured 2,911 identical, 0
            # different, 1,063 blank. That measurement is of the RESTING state, though - the
            # column earns its keep in the minutes after a fix, when the flat list is still
            # stale and this is what tells you the item is already done. Which is exactly
            # when this tab is open. So it stays.
            $userName = @{}
            if ($UserId) {
                try {
                    foreach ($u in @((Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Series,Movie&Fields=Path&EnableImages=false&Limit=100000&userId=$UserId" -Headers $headers -ErrorAction Stop).Items)) {
                        if ($u.Id) { $userName[$u.Id] = $u.Name }
                    }
                } catch { }
            }

            # OriginalTitle in particular is absent on most items; under StrictMode reading it
            # would abort this row and the item would never be compared at all.
            $needed = 'Name', 'OriginalTitle', 'Path', 'Type', 'Id', 'ProductionYear'
            $items = @($items | ForEach-Object {
                foreach ($f in $needed) { if (-not $_.PSObject.Properties[$f]) { $_ | Add-Member -NotePropertyName $f -NotePropertyValue $null } }
                $_
            })
            @($items | ForEach-Object {
                $it = $_
                $rawLeaf = ($it.Path -replace '[\\/]+$','') -split '[\\/]' | Select-Object -Last 1
                # Movie paths are usually the video file: use its parent folder as the leaf.
                $isFile = $rawLeaf -match '\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg|iso)$'
                $folderServerPath = if ($isFile) { ($it.Path -replace '[\\/]+$','') -replace '[\\/][^\\/]+$','' } else { $it.Path -replace '[\\/]+$','' }
                $leaf = if ($isFile) { $folderServerPath -split '[\\/]' | Select-Object -Last 1 } else { $rawLeaf }

                # Compare the folder against BOTH the localized name AND the original title,
                # taking the better match - this clears the common "German name vs English
                # release folder" (or vice-versa) case, which is not a real mis-match.
                $ftok = @(& $tokenize (& $folderTitle $leaf))
                if ($ftok.Count -eq 0) { return }
                $ovName = & $jaccard $ftok @(& $tokenize $it.Name)
                $ovOrig = if ($it.OriginalTitle) { & $jaccard $ftok @(& $tokenize $it.OriginalTitle) } else { -1 }
                $overlap = [Math]::Max($ovName, $ovOrig)
                if ($overlap -lt 0) { return }   # no comparable tokens on either side
                if ($overlap -ge $MismatchThreshold) { return }
                # Safety net for word-splitting/spelling ("Dragon Ball" vs "Dragonball"):
                # if the squished folder title contains the name or original (or vice versa),
                # it is the same title written differently - not a real mismatch.
                $fsq = & $squish (& $folderTitle $leaf)
                if ((& $substringMatch $fsq (& $squish $it.Name)) -or
                    ($it.OriginalTitle -and (& $substringMatch $fsq (& $squish $it.OriginalTitle)))) { return }

                # Path is synthesised so the shared "open folder" helper (which opens the
                # PARENT of Path) lands on the item's OWN folder for both movies and series.
                [pscustomobject]@{
                    JellyfinName     = $it.Name
                    JellyfinNameUser = if ($userName.ContainsKey($it.Id)) { $userName[$it.Id] } else { '' }
                    Folder       = $leaf
                    Kind         = if ($it.Type -eq 'Movie') { $Lang.KindMovie } else { $Lang.KindSeries }
                    # Kind is the translated label; Type stays the language-independent
                    # value the diagnosis and the fetcher lookup work with.
                    Type         = $it.Type
                    Overlap      = '{0} %' -f [int][Math]::Round($overlap * 100)
                    OverlapVal   = [double]$overlap
                    Path         = ($folderServerPath.TrimEnd('/','\') + '/' + $leaf)
                    # The item's real folder - stable key for the "checked & OK" list.
                    FolderPath   = $folderServerPath.TrimEnd('/','\')
                    Series       = $leaf
                    SeriesId     = $it.Id
                }
            # Path as a third key, same reason as on the no-provider-id tab: two folders of
            # one series share the overlap AND the name, and Sort-Object is not stable, so
            # those rows swapped between runs. Path is unique.
            } | Sort-Object OverlapVal, JellyfinName, Path)
        }

        # Tab 5: everything Jellyfin failed to identify - not a single provider id. Without
        # one there is no metadata at all, and no other tab notices: nothing is "missing"
        # (there is no episode list to compare against), the files sit in proper seasons, and
        # the folder name usually MATCHES the derived name - that is exactly why the lookup
        # failed. Case in point: "Batman.S01.1966...", from which Jellyfin derives the series
        # name "Batman S01" and finds nothing under it.
        $scanNoIdScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            # A StrictMode violation is a NON-terminating error by default: inside a
            # Where-Object it drops that one row and the scan carries on, so the tab ends
            # up short and nothing looks broken. Measured: tab 5 returned 103 of 154 rows
            # that way. 'Stop' makes it kill the scan instead - loud beats quietly wrong.
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            # Ids that establish identity. TvdbCollection/TvdbSlug/TmdbCollection come along
            # for the ride with a real id and say nothing on their own.
            $real = @{}
            foreach ($k in @('Tmdb','Tvdb','Imdb','AniList','AniDb','AniSearch','TvRage','Zap2It')) { $real[$k] = $true }

            # No userId - deliberately, exactly like the mismatch scan: merged and orphaned
            # entries stay visible that way, and those are the ones worth seeing here.
            # Split for the same reason as the mismatch tab, and mirroring NoProviderIdScan:
            # without a user this loses 678 films and gains 204 BoxSet folders. Here the cost
            # is worse than a wrong row - a film that never arrives cannot be reported as
            # having no provider id, so the tab would be quietly short.
            $fetch = {
                param($type, $user)
                $q = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=$type" +
                     "&Fields=Path,ProviderIds,ProductionYear&EnableImages=false&Limit=100000"
                if ($user) { $q += "&userId=$user" }
                # Assigned before @() - see the mismatch scan for what the wrapper does to a
                # response that Invoke-RestMethod hands along as one object.
                $r = Invoke-RestMethod -Uri $q -Headers $headers -ErrorAction Stop
                @($r.Items)
            }
            $items = @()
            try {
                $items = @(@(& $fetch 'Series' $null) + @(& $fetch 'Movie' $UserId) |
                    Where-Object { $_.Path -and $_.Name })
            } catch { }
            $State.Total = [Math]::Max($items.Count, 1)
            $State.Done = 0

            $needed = 'Name', 'Path', 'ProviderIds', 'ProductionYear', 'Type', 'Id'
            $items = @($items | ForEach-Object {
                foreach ($f in $needed) { if (-not $_.PSObject.Properties[$f]) { $_ | Add-Member -NotePropertyName $f -NotePropertyValue $null } }
                $_
            })
            @($items | ForEach-Object {
                $it = $_
                $State.Done++
                $ids = @()
                # An item with NO provider id at all has an EMPTY ProviderIds object, and
                # .Properties.Name on an empty collection is itself a StrictMode error - on
                # exactly the items this tab exists to find. Count the properties first.
                if ($it.ProviderIds -and @($it.ProviderIds.PSObject.Properties).Count -gt 0)
                {
                    $ids = @($it.ProviderIds.PSObject.Properties | ForEach-Object { $_.Name } | Where-Object { $real[$_] })
                }
                if ($ids.Count -gt 0) { return }

                $rawLeaf = ($it.Path -replace '[\\/]+$','') -split '[\\/]' | Select-Object -Last 1
                # A movie's path is usually the video file itself; its folder is the useful one.
                $isFile = $rawLeaf -match '\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg|iso)$'
                $folderServerPath = if ($isFile) { ($it.Path -replace '[\\/]+$','') -replace '[\\/][^\\/]+$','' } else { $it.Path -replace '[\\/]+$','' }
                $leaf = if ($isFile) { $folderServerPath -split '[\\/]' | Select-Object -Last 1 } else { $rawLeaf }

                [pscustomobject]@{
                    Kind         = if ($it.Type -eq 'Movie') { $Lang.KindMovie } else { $Lang.KindSeries }
                    Type         = $it.Type
                    JellyfinName = $it.Name
                    # No JellyfinNameUser on purpose: an item without a provider id is never
                    # merged, so a user-scoped name says nothing here. Its absence makes the
                    # shared diagnosis drop that field instead of printing an empty one.
                    Year         = $it.ProductionYear
                    Folder       = $leaf
                    # Same trick as tab 4: "open folder" opens the PARENT of Path, so append
                    # the leaf once more to land on the item's own folder.
                    Path         = ($folderServerPath.TrimEnd('/','\') + '/' + $leaf)
                    # Presence of FolderPath is what routes Ctrl+D to the item diagnosis.
                    FolderPath   = $folderServerPath.TrimEnd('/','\')
                    Series       = $leaf
                    SeriesId     = $it.Id
                }
            # Path as a third key, and it is not decoration: two folders of one series carry
            # the SAME Kind and the SAME JellyfinName, so Kind+Name is a tie for them - and
            # Sort-Object is not a stable sort, so those rows swapped places between runs for
            # no reason anyone could see. Measured: 15 of 149 rows sat in a tie. Path is
            # unique, so the order is now defined.
            } | Sort-Object Kind, JellyfinName, Path)
        }

        # ONE scan, THREE tabs: Layout, DupSeason and DeadEnd all fall out of the same
        # Series/Season/Episode lists, so fetching once and splitting the rows here is the
        # difference between one pass over the library and three. Each row carries the key
        # of the tab it belongs to; $bind_scan hands each grid its share.
        #
        # Deliberately NOT user-scoped, and that is the whole trick. With a userId Jellyfin
        # MERGES the per-folder series entries - measured 1,585 series without one against
        # 522 with one - and six of the seven SeriesWithoutFiles findings vanish in that
        # merge while the seventh reports ChildCount=10 and looks healthy. The unmerged view
        # is exactly what these three checks are about.
        #
        # Cost over plain HTTP, measured 2026-07-30: series 0.1 s, seasons 6.9 s, real
        # episodes 14.4 s. The JFLint plugin answers all five questions off the database
        # instead; see HANDOVER-jflint-layout-endpoint.md for what it has to return.
        $scanLayoutScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            # A StrictMode violation is a NON-terminating error by default: inside a
            # Where-Object it drops that one row and the scan carries on, so the tab ends
            # up short and nothing looks broken. 'Stop' makes it kill the scan instead.
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            $State.Total = -1

            # The five questions, each of which the plugin offers twice - "…DB" straight off
            # the database, the bare name via ILibraryManager. Whatever the plugin cannot
            # answer is computed below from plain HTTP, so a missing plugin costs speed and
            # nothing else.
            $kinds = 'PhantomSeason', 'SeasonFolderWithoutVideo', 'DuplicateSeasonNumber',
                     'SeriesWithoutFiles', 'OrphanedItem'
            $found = @{}
            # Which checks had to drop a stage, RECORDED rather than printed: there is no
            # host in this runspace, so anything written here would go to a stream nobody
            # reads. The driver prints them in colour once the scan binds.
            $fallbacks = [System.Collections.Generic.List[object]]::new()
            $State.Fallbacks = @()
            foreach ($kind in $kinds)
            {
                # Stage 1: "…DB", straight off the database. Stage 2: the bare name, via
                # ILibraryManager - same answer, far slower, but it survives a schema change
                # that takes the database route away. Stage 3 is below: compute it here.
                $reason = $null
                foreach ($route in "${kind}DB", $kind)
                {
                    try
                    {
                        # Invoke-WebRequest and not Invoke-RestMethod: the latter hands the
                        # whole array to the pipeline as ONE Object[], so @(...) wraps it a
                        # second time and Count comes out 1 instead of N. Measured.
                        $body = (Invoke-WebRequest -Uri "$ServerUrl/JFLint/$route" -Headers $headers).Content
                        $found[$kind] = @($body | ConvertFrom-Json)
                        # Answered, but only by the slow route - say so, or the tool merely
                        # looks sluggish and nobody learns why.
                        if ($route -eq $kind) { $fallbacks.Add([pscustomobject]@{ Kind = $kind; Stage = 2; Reason = $reason }) }
                        break
                    }
                    catch
                    {
                        # Only HttpResponseException carries a status code; a network-level
                        # failure is an HttpRequestException with no .Response at all, and
                        # reading it blind is a StrictMode error. Measured, both shapes.
                        $status = if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
                        # A rejected key must NOT quietly drop the run onto the slow path:
                        # the tool would then look merely slow instead of misconfigured.
                        if ($status -eq 401 -or $status -eq 403) { throw }
                        $reason = if ($status) { "HTTP $status" } else { $_.Exception.GetType().Name }
                    }
                }
                if (-not $found.ContainsKey($kind)) { $fallbacks.Add([pscustomobject]@{ Kind = $kind; Stage = 3; Reason = $reason }) }
            }
            $State.Fallbacks = @($fallbacks)

            if ($found.Count -lt $kinds.Count)
            {
                $State.Phase = $Lang.PhaseRows
                $get = {
                    param($type)
                    $u = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=$type&Fields=Path,ParentId&EnableImages=false&Limit=200000"
                    try { @((Invoke-RestMethod -Uri $u -Headers $headers -ErrorAction Stop).Items) } catch { @() }
                }
                # ALL episode rows, virtual ones included, and "real" is decided here by the
                # presence of a Path. Measured: of 30,088 rows exactly 25,440 carry one, which
                # is precisely what IsMissing=false returns - the two are equivalent, so the
                # server-side filter buys nothing and costs the orphan check its completeness.
                # A virtual row can dangle just as well as a real one, and asking the server
                # for the smaller set would hide that for 3.9 s of saved transfer.
                # The 4,648 virtual rows must never count as CONTENT, though: every check
                # below that means "has a file" goes through $realBy*, never $anyBy*.
                $series  = & $get 'Series'
                $seasons = & $get 'Season'
                $eps     = & $get 'Episode'
                # Jellyfin leaves absent fields out entirely; reading one under StrictMode
                # would kill the scan on exactly the rows this scan is about (a season with
                # no number, an episode with no path).
                $fill = {
                    param($items, $names)
                    @($items | ForEach-Object {
                        foreach ($f in $names) { if (-not $_.PSObject.Properties[$f]) { $_ | Add-Member -NotePropertyName $f -NotePropertyValue $null } }
                        $_
                    })
                }
                $series  = & $fill $series  @('Id', 'Name', 'Path', 'ParentId')
                # 'Type' is in both lists because the orphan finding carries it now, and an
                # item whose Type happened to be absent would otherwise throw at exactly the
                # moment a finding is being built.
                $seasons = & $fill $seasons @('Id', 'Type', 'Name', 'Path', 'IndexNumber', 'SeriesId', 'SeriesName', 'ParentId')
                $eps     = & $fill $eps     @('Id', 'Type', 'Name', 'Path', 'SeriesId', 'SeasonId', 'SeriesName', 'ParentId')
                $State.Total = [Math]::Max($series.Count + $seasons.Count + $eps.Count, 1)
                $State.Done = $State.Total

                $seriesIds = [System.Collections.Generic.HashSet[string]]::new([string[]]@($series  | ForEach-Object { [string]$_.Id }))
                $seasonIds = [System.Collections.Generic.HashSet[string]]::new([string[]]@($seasons | ForEach-Object { [string]$_.Id }))
                # ParentId does not point at one KIND of thing - a season's parent is a
                # series, an episode's is a season - so it is checked against everything.
                $allIds    = [System.Collections.Generic.HashSet[string]]::new([string[]]@(
                    @($series) + @($seasons) + @($eps) | ForEach-Object { [string]$_.Id }))
                $realBySeason = @{}
                $realBySeries = @{}
                $anyBySeries  = @{}
                foreach ($e in $eps)
                {
                    if ($e.SeriesId) { $anyBySeries[[string]$e.SeriesId] = [int]$anyBySeries[[string]$e.SeriesId] + 1 }
                    if (-not $e.Path) { continue }
                    if ($e.SeasonId) { $realBySeason[[string]$e.SeasonId] = [int]$realBySeason[[string]$e.SeasonId] + 1 }
                    if ($e.SeriesId) { $realBySeries[[string]$e.SeriesId] = [int]$realBySeries[[string]$e.SeriesId] + 1 }
                }
                # Same object shape the plugin returns, so everything below is one code path.
                # Structured fields, no composed prose and no numbers inside strings: every
                # sentence the user reads is built from lang/*.json further down.
                # ItemId and ItemType are in here because the ORPHAN rows are read for them
                # further down, when the removal victim is built - and the plugin sends them
                # while this local shape did not. Under StrictMode that is not a null, it is
                # "The property 'ItemId' cannot be found on this object", which is the third
                # time the same defect has come out of the three stages returning different
                # fields. Dormant so far only because the plugin answers and there are no
                # orphans; the first one on a server without the plugin would have killed the
                # scan, and the driver's catch would have turned that into a silent 0.
                $finding = {
                    param($kind, $name, $seriesName, $path, $itemId = $null, $itemType = $null)
                    [pscustomobject]@{ Kind = $kind; ItemId = $itemId; ItemType = $itemType
                                       Name = $name; SeriesName = $seriesName; Path = $path
                                       SeasonNumber = $null; GroupSize = $null; EpisodeRowCount = $null
                                       DanglingLink = $null; DanglingId = $null }
                }
                # An unset link is ABSENT over HTTP, but at the database layer it is
                # Guid.Empty - BaseItemRepository.Map() normalises ParentId to null and
                # assigns SeriesId/SeasonId raw from non-nullable Guids. Both forms are
                # rejected here, so this predicate says the same thing on either source.
                $isSet = { param($v) $v -and [string]$v -ne '00000000-0000-0000-0000-000000000000' }
                $withFolder = @($seasons | Where-Object { $_.Path })
                if (-not $found.ContainsKey('PhantomSeason'))
                {
                    $found['PhantomSeason'] = @($withFolder |
                        Where-Object { $null -eq $_.IndexNumber -and $realBySeason.ContainsKey([string]$_.Id) } |
                        ForEach-Object { & $finding 'PhantomSeason' $_.Name $_.SeriesName $_.Path })
                }
                if (-not $found.ContainsKey('SeasonFolderWithoutVideo'))
                {
                    $found['SeasonFolderWithoutVideo'] = @($withFolder |
                        Where-Object { -not $realBySeason.ContainsKey([string]$_.Id) } |
                        ForEach-Object { & $finding 'SeasonFolderWithoutVideo' $_.Name $_.SeriesName $_.Path })
                }
                if (-not $found.ContainsKey('DuplicateSeasonNumber'))
                {
                    # Seasons with no series would all share the key (empty, IndexNumber) and
                    # report each other as duplicates, so they are out before grouping.
                    $dupes = @($seasons | Where-Object { $null -ne $_.IndexNumber -and (& $isSet $_.SeriesId) } |
                        Group-Object SeriesId, IndexNumber | Where-Object { $_.Count -gt 1 })
                    $found['DuplicateSeasonNumber'] = @(foreach ($d in $dupes) {
                        foreach ($s in $d.Group) {
                            $f = & $finding 'DuplicateSeasonNumber' $s.Name $s.SeriesName $s.Path
                            $f.SeasonNumber = [int]$s.IndexNumber
                            $f.GroupSize = [int]$d.Count
                            $f
                        }
                    })
                }
                if (-not $found.ContainsKey('SeriesWithoutFiles'))
                {
                    $found['SeriesWithoutFiles'] = @($series |
                        Where-Object { $_.Path -and -not $realBySeries.ContainsKey([string]$_.Id) } |
                        ForEach-Object {
                            $f = & $finding 'SeriesWithoutFiles' $_.Name $_.Name $_.Path
                            # Real AND virtual together - that is the number that says what
                            # is wrong: "78 rows, none of them with a file".
                            $f.EpisodeRowCount = [int]$anyBySeries[[string]$_.Id]
                            $f
                        })
                }
                if (-not $found.ContainsKey('OrphanedItem'))
                {
                    # A child whose parent is simply not there any more. Rare - one hit in a
                    # library of 30,000 episodes - but nothing else shows it at all: the API
                    # lists the row without ever revealing that its parent is gone.
                    #
                    # ONE finding per ITEM, not per link. A vanished series takes BOTH of its
                    # child's links with it: the Young Sheldon row has SeriesId *and* ParentId
                    # pointing at the same missing series (measured), so counting per link
                    # would report it twice and the expected 1 would be a 2. Fixed precedence
                    # SeriesId > SeasonId > ParentId, so the answer is stable and the most
                    # telling link is the one named. Nothing is lost: an item whose ONLY
                    # dangling link is ParentId still reports, carrying that name.
                    $linkOrder = @(@('SeriesId', $seriesIds), @('SeasonId', $seasonIds), @('ParentId', $allIds))
                    $firstDangling = {
                        param($items)
                        @($items | ForEach-Object {
                            $item = $_
                            foreach ($pair in $linkOrder)
                            {
                                # Not every kind carries every link - a Season has no
                                # SeasonId at all - and under StrictMode reading it is an
                                # ERROR, not a $null. That killed the whole scan and the
                                # driver's catch turned it into a silent "0 findings".
                                $prop = $item.PSObject.Properties[$pair[0]]
                                if (-not $prop) { continue }
                                $value = $prop.Value
                                if ((& $isSet $value) -and -not $pair[1].Contains([string]$value))
                                {
                                    $f = & $finding 'OrphanedItem' $item.Name $item.SeriesName $item.Path `
                                            ([string]$item.Id) ([string]$item.Type)
                                    $f.DanglingLink = $pair[0]
                                    $f.DanglingId = [string]$value
                                    $f
                                    break
                                }
                            }
                        })
                    }
                    $found['OrphanedItem'] = @(@(& $firstDangling $seasons) + @(& $firstDangling $eps))
                }
            }
            else
            {
                $State.Total = 1
                $State.Done = 1
            }

            # Whatever answered, the fields may be missing rather than null - Jellyfin's
            # serializer omits nulls, and so does ours.
            foreach ($kind in $kinds)
            {
                if (-not $found.ContainsKey($kind)) { $found[$kind] = @() }
                $found[$kind] = @($found[$kind] | ForEach-Object {
                    foreach ($f in 'Kind', 'ItemId', 'ItemType', 'Name', 'SeriesName', 'Path',
                                   'SeasonNumber', 'GroupSize', 'EpisodeRowCount', 'DanglingLink', 'DanglingId') {
                        if (-not $_.PSObject.Properties[$f]) { $_ | Add-Member -NotePropertyName $f -NotePropertyValue $null }
                    }
                    # A SERIES has no SeriesName - it IS the series - so SeriesWithoutFiles
                    # comes back without one and the column showed blank rows. Not a fault of
                    # the plugin, which is right to omit it; the caller has to know that the
                    # name of the thing is in Name when SeriesName is empty.
                    if ([string]::IsNullOrWhiteSpace([string]$_.SeriesName)) { $_.SeriesName = $_.Name }
                    $_
                })
            }

            $rows = [System.Collections.Generic.List[object]]::new()
            # $sortKey is what the Finding column sorts on. Sorting the SENTENCE compares
            # text, so 150 lands between 13 and 190 - right for a dictionary, wrong for
            # everything else. 0 where the finding carries no number, which leaves those
            # groups in the order they were built.
            # Removable/Victims are on EVERY row, not only the orphans: under StrictMode the
            # removal handler reading a property that some rows lack would throw, and the
            # rows of this scan all end up in the same grids.
            $add = {
                param($tabKey, $group, $series, $finding, $path, $sortKey = 0, $victims = @())
                $rows.Add([pscustomobject]@{
                    TabKey = $tabKey; Group = $group; Series = $series; Finding = $finding
                    SortKey = [int]$sortKey; JellyfinFolder = $path; IsPlaceholder = $false
                    Removable = ($victims.Count -gt 0); Victims = $victims })
            }
            # Layout and DupSeason group by SERIES - one series can own dozens of these
            # folders, and the count per series is the number worth seeing. DeadEnd groups by
            # KIND, because its three findings have nothing to do with one another.
            $perSeries = {
                param($findings)
                $c = @{}
                foreach ($f in $findings) { $c[[string]$f.SeriesName] = [int]$c[[string]$f.SeriesName] + 1 }
                $c
            }
            $phantomPer = & $perSeries $found['PhantomSeason']
            foreach ($f in @($found['PhantomSeason'] | Sort-Object SeriesName, Name))
            {
                & $add 'Layout' ($Lang.TabLayoutGroup -f $f.SeriesName, $phantomPer[[string]$f.SeriesName]) $f.SeriesName $f.Name $f.Path
            }
            $dupPer = & $perSeries $found['DuplicateSeasonNumber']
            foreach ($f in @($found['DuplicateSeasonNumber'] | Sort-Object SeriesName, SeasonNumber, Name))
            {
                & $add 'DupSeason' ($Lang.TabDupSeasonGroup -f $f.SeriesName, $dupPer[[string]$f.SeriesName]) `
                    $f.SeriesName ($Lang.TabDupSeasonFinding -f $f.SeasonNumber, $f.GroupSize) $f.Path $f.SeasonNumber
            }
            foreach ($f in @($found['SeriesWithoutFiles'] | Sort-Object Name))
            {
                & $add 'DeadEnd' $Lang.TabDeadEndGroupNoFiles $f.SeriesName ($Lang.TabDeadEndNoFiles -f $f.EpisodeRowCount) $f.Path $f.EpisodeRowCount
            }
            foreach ($f in @($found['SeasonFolderWithoutVideo'] | Sort-Object SeriesName, Name))
            {
                & $add 'DeadEnd' $Lang.TabDeadEndGroupNoVideo $f.SeriesName $f.Name $f.Path
            }
            foreach ($f in @($found['OrphanedItem'] | Sort-Object SeriesName, Name))
            {
                # These rows CAN be removed: the entry points at a parent that no longer
                # exists, so it is a database leftover. WinPath stays empty - the disk gate
                # then skips it, correctly, because there is no file behind it. Where the
                # plugin did report a path, it is carried so the diagnosis can show it.
                $orphanPath = if ($f.PSObject.Properties['Path']) { [string]$f.Path } else { '' }
                $victim = , [pscustomobject]@{
                    Id = [string]$f.ItemId; Type = [string]$f.ItemType
                    Name = [string]$f.Name; Path = $orphanPath; WinPath = '' }
                & $add 'DeadEnd' $Lang.TabDeadEndGroupOrphan $f.SeriesName `
                    ($Lang.TabDeadEndOrphan -f $f.DanglingLink, $f.DanglingId) $f.Path 0 $victim
            }

            # An empty check still gets a header, so its group needs one row - marked as a
            # placeholder so it cannot inflate the tab's count. DeadEnd's three groups are
            # fixed and each gets one; Layout and DupSeason group by series, so an empty tab
            # has no group at all and gets a single "nothing found" line instead.
            $deadEndGroups = @($Lang.TabDeadEndGroupNoFiles, $Lang.TabDeadEndGroupNoVideo, $Lang.TabDeadEndGroupOrphan)
            $placeholder = {
                param($tabKey, $group, $text)
                $rows.Add([pscustomobject]@{ TabKey = $tabKey; Group = $group; Series = $text
                                             Finding = ''; SortKey = 0; JellyfinFolder = ''; IsPlaceholder = $true })
            }
            foreach ($g in $deadEndGroups)
            {
                if (-not @($rows | Where-Object { $_.TabKey -eq 'DeadEnd' -and $_.Group -eq $g }).Count) { & $placeholder 'DeadEnd' $g $Lang.TabDeadEndEmpty }
            }
            if (-not @($rows | Where-Object { $_.TabKey -eq 'Layout' }).Count)    { & $placeholder 'Layout'    $Lang.TabLayoutEmpty    '' }
            if (-not @($rows | Where-Object { $_.TabKey -eq 'DupSeason' }).Count) { & $placeholder 'DupSeason' $Lang.TabDupSeasonEmpty '' }

            # The count belongs in the group NAME, not an ItemCount binding: an empty group
            # carries a placeholder row, and ItemCount would then read (1) where it is (0).
            # Only DeadEnd's labels have a {0} - the other two already carry their count from
            # $perSeries above, so seeding every group with 0 keeps this one loop honest.
            $perGroup = @{}
            foreach ($g in $deadEndGroups) { $perGroup[$g] = 0 }
            foreach ($r in $rows) { if (-not $r.IsPlaceholder -and $perGroup.ContainsKey($r.Group)) { $perGroup[$r.Group] = [int]$perGroup[$r.Group] + 1 } }
            foreach ($r in $rows) { if ($perGroup.ContainsKey($r.Group)) { $r.Group = $r.Group -f $perGroup[$r.Group] } }
            # Emitted one by one, like every other scan: the driver does
            # @($ps.EndInvoke(...)), so a comma-wrapped array would arrive as ONE row.
            @($rows)
        }

        # The Subtitles tab, on demand: two checks that need the DISK, not the API. Both come
        # out of ONE traversal per library root - 12,929 directories over SMB, 100 s all told,
        # which is why this sits behind a button instead of running at startup.
        # It was 450 s before two fixes worth remembering: the roots were walked TWICE (once
        # -Directory, once -Filter *.idx), and every .idx header was read even inside a Subs
        # folder - where a missing language tag is normal, so those 6,141 rows said nothing.
        $scanSubsScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            $ErrorActionPreference = 'Stop'

            $mappings  = @($Extra.Mappings | Where-Object { $null -ne $_ })
            $baseNames = @($Extra.BaseFolders | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($mappings.Count -eq 0 -or $baseNames.Count -eq 0) { $State.Total = 1; $State.Done = 1; return @() }

            $roots = [System.Collections.Generic.List[string]]::new()
            foreach ($m in $mappings) {
                foreach ($b in $baseNames) {
                    $p = Join-Path $m.LocalPath $b
                    if (Test-Path -LiteralPath $p) { $roots.Add($p) }
                }
            }
            $State.Total = [Math]::Max($roots.Count, 1)
            $State.Done = 0

            # Language tokens normalised to their two-letter form, so "de", "deu", "ger" and
            # "german" all compare equal. .NET only knows the ISO 639-2/T three-letter name
            # (deu), so the twenty languages where the bibliographic form (639-2/B) differs
            # are added by hand - "ger" is exactly such a case, and it is the one that matters
            # here. Same idea as Jellyfin's FindLanguageInfo, which matches against a
            # collection holding both forms.
            $toTwoLetter = @{}
            foreach ($ci in [System.Globalization.CultureInfo]::GetCultures([System.Globalization.CultureTypes]::NeutralCultures)) {
                if ([string]::IsNullOrWhiteSpace($ci.TwoLetterISOLanguageName)) { continue }
                $zwei = $ci.TwoLetterISOLanguageName.ToLowerInvariant()
                if ($zwei.Length -ne 2) { continue }
                $toTwoLetter[$zwei] = $zwei
                if ($ci.ThreeLetterISOLanguageName) { $toTwoLetter[$ci.ThreeLetterISOLanguageName.ToLowerInvariant()] = $zwei }
                if ($ci.EnglishName) { $toTwoLetter[$ci.EnglishName.ToLowerInvariant()] = $zwei }
            }
            foreach ($mapping in @('ger=de','fre=fr','dut=nl','chi=zh','cze=cs','gre=el','ice=is','mac=mk',
                                'may=ms','rum=ro','slo=sk','alb=sq','arm=hy','baq=eu','bur=my','geo=ka',
                                'per=fa','tib=bo','wel=cy','deutsch=de')) {
                $t = $mapping.Split('='); $toTwoLetter[$t[0]] = $t[1]
            }

            $videoExtensions   = @('.mkv','.mp4','.avi','.m4v','.ts','.m2ts','.mts','.mov','.wmv','.webm','.mpg','.mpeg','.iso')
            $subExtensions     = @('.srt','.idx','.sub','.ass','.ssa','.ssf','.smi','.vtt','.sup')
            $subFolderNames = @('subs','subtitles','untertitel')

            $rows = [System.Collections.Generic.List[object]]::new()
            foreach ($w in $roots)
            {
                $State.Phase = $Lang.TabSubsScanRunning -f (Split-Path $w -Leaf)
                # ONE traversal per root, then split. Two passes (once -Directory, once
                # -Filter *.idx) walked every share twice and cost 450 s all told.
                $entries = @()
                try { $entries = @(Get-ChildItem -LiteralPath $w -Recurse -ErrorAction SilentlyContinue) } catch { }
                $dirs   = @($entries | Where-Object { $_.PSIsContainer })
                $files = @($entries | Where-Object { -not $_.PSIsContainer })
                # Folder -> its files, so nothing below has to touch the disk again.
                $filesByFolder = @{}
                foreach ($f in $files)
                {
                    $dn = $f.DirectoryName
                    if (-not $filesByFolder.ContainsKey($dn)) { $filesByFolder[$dn] = [System.Collections.Generic.List[object]]::new() }
                    $filesByFolder[$dn].Add($f)
                }

                foreach ($d in $dirs)
                {
                    # 1. Subtitles in a subfolder. MediaInfoResolver searches ONLY the
                    #    video's own folder, so for Jellyfin these files do not exist.
                    if ($subFolderNames -contains $d.Name.ToLowerInvariant())
                    {
                        $inside = if ($filesByFolder.ContainsKey($d.FullName)) { $filesByFolder[$d.FullName] } else { @() }
                        $subs = @($inside | Where-Object { $subExtensions -contains $_.Extension.ToLowerInvariant() })
                        if ($subs.Count -gt 0)
                        {
                            $parent = $d.Parent
                            $siblings = if ($filesByFolder.ContainsKey($parent.FullName)) { $filesByFolder[$parent.FullName] } else { @() }
                            $videos = @($siblings | Where-Object { $videoExtensions -contains $_.Extension.ToLowerInvariant() })
                            # -f OUTSIDE the .Add(...) argument list: inside one, PowerShell
                            # splits on the commas before the operator runs, so -f would see
                            # only the first value and throw a FormatException.
                            $finding = $Lang.TabSubsFolder -f $subs.Count, $d.Name, $videos.Count
                            $rows.Add([pscustomobject]@{
                                Group  = $Lang.TabSubsGroupFolder
                                Series = $parent.Name
                                Finding = $finding
                                # The column sorts on THIS, not on the text. Sorting the
                                # sentence puts 150 between 13 and 190, which is what a
                                # string comparison does and never what anyone wants.
                                # Files plus videos: the size of the job in that folder.
                                SortKey = $subs.Count + $videos.Count
                                JellyfinFolder = $d.FullName
                                IsPlaceholder = $false })
                        }
                    }
                }

                # 2. VobSub: the id: header against the language part of the file name. Different
                #    consumers read different sources - ffmpeg the header, Jellyfin the
                #    name - so a contradicting file shows a different language depending on
                #    which player is used.
                #    ONLY for files NEXT TO the video: what sits in a Subs folder is already
                #    reported by check 1, and a language tag in the name is not customary there
                #    anyway - that produced 6,141 rows saying nothing, with "Subs" as the series.
                $idxFiles = @($files | Where-Object {
                    $_.Extension -eq '.idx' -and $subFolderNames -notcontains $_.Directory.Name.ToLowerInvariant() })
                foreach ($f in $idxFiles)
                {
                    $headerLang = $null
                    try {
                        foreach ($z in (Get-Content -LiteralPath $f.FullName -TotalCount 80 -ErrorAction Stop)) {
                            if ($z -match '^\s*id:\s*([A-Za-z]{2,3})\b') { $headerLang = $Matches[1].ToLowerInvariant(); break }
                        }
                    } catch { }
                    if (-not $headerLang) { continue }          # no header, nothing to compare
                    if (-not $toTwoLetter.ContainsKey($headerLang)) { continue }
                    $headerTwoLetter = $toTwoLetter[$headerLang]

                    $parts = $f.BaseName.Split('.')
                    $lastPart = if ($parts.Count -gt 1) { $parts[-1].ToLowerInvariant() } else { '' }
                    $nameTwoLetter = if ($lastPart -and $toTwoLetter.ContainsKey($lastPart)) { $toTwoLetter[$lastPart] } else { $null }

                    # Again: build the text BEFORE the .Add(...) call - see the note above.
                    $finding = $null
                    if     ($null -eq $nameTwoLetter)      { $finding = $Lang.TabSubsLangMissing -f $headerLang }
                    elseif ($nameTwoLetter -ne $headerTwoLetter)  { $finding = $Lang.TabSubsLangMismatch -f $headerLang, $lastPart }
                    if ($finding)
                    {
                        $rows.Add([pscustomobject]@{
                            Group  = $Lang.TabSubsGroupLang
                            Series = $f.Directory.Name
                            Finding = $finding
                            # No number in this finding - it names two languages. 0 keeps
                            # the group in its natural order when the column is sorted.
                            SortKey = 0
                            JellyfinFolder = $f.FullName
                            IsPlaceholder = $false })
                    }
                }
                $State.Done++
            }
            $State.Phase = $null

            foreach ($g in @($Lang.TabSubsGroupFolder, $Lang.TabSubsGroupLang))
            {
                if (-not @($rows | Where-Object { $_.Group -eq $g }).Count)
                {
                    $rows.Add([pscustomobject]@{ Group = $g; Series = $Lang.TabSubsEmpty; Finding = ''; SortKey = 0; JellyfinFolder = ''; IsPlaceholder = $true })
                }
            }
            $proReal = @{}
            foreach ($g in @($Lang.TabSubsGroupFolder, $Lang.TabSubsGroupLang)) { $proReal[$g] = 0 }
            foreach ($r in $rows) { if (-not $r.IsPlaceholder) { $proReal[$r.Group] = [int]$proReal[$r.Group] + 1 } }
            foreach ($r in $rows) { $r.Group = $r.Group -f $proReal[$r.Group] }
            # Sorted, because until now the order was whatever the filesystem happened to
            # enumerate - which differs between two runs and between two implementations, and
            # is not an order anyone asked for. JellyfinFolder is the full path and unique per
            # row, so this is total.
            @($rows | Sort-Object Group, JellyfinFolder)
        }

        $scanOrphanDirsScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            # A StrictMode violation is a NON-terminating error by default: inside a
            # Where-Object it drops that one row and the scan carries on, so the tab ends
            # up short and nothing looks broken. Measured: tab 5 returned 103 of 154 rows
            # that way. 'Stop' makes it kill the scan instead - loud beats quietly wrong.
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            # Filtered, not just wrapped: @($null) is a ONE-element array holding $null, so
            # an unconfigured MediaFolders would sail past the Count check below and then
            # be used as a folder name.
            $mappings  = @($Extra.Mappings | Where-Object { $null -ne $_ })
            $baseNames = @($Extra.BaseFolders | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($mappings.Count -eq 0 -or $baseNames.Count -eq 0) { $State.Total = 1; $State.Done = 1; return @() }

            # Every path any library watches, translated to Windows and normalised, so the
            # comparison below is a plain string match. Longest prefix wins in the mapping,
            # same rule as the open-folder feature. A location no mapping covers is NOT
            # checked at all: Jellyfin's own data directory (collections) and mount points
            # outside the shares are unreachable from here, and reporting them as gone
            # would be a false alarm, not a finding.
            $libraryPaths = New-Object System.Collections.Generic.HashSet[string] ([StringComparer]::OrdinalIgnoreCase)
            $goneRows = New-Object System.Collections.Generic.List[object]
            try {
                # Plain assignment, NOT @(Invoke-RestMethod ...): the call already returns an
                # array and @() wraps it into a single element, so the loop would run once
                # with $lib being the whole array - $lib.Name then yields every name at once.
                $libraries = Invoke-RestMethod -Uri "$ServerUrl/Library/VirtualFolders" -Headers $headers -ErrorAction Stop
                foreach ($lib in $libraries) {
                    foreach ($loc in @($lib.Locations)) {
                        $mapping = @($mappings | Where-Object { $loc.StartsWith($_.JellyfinPath, [StringComparison]::OrdinalIgnoreCase) } | Sort-Object { $_.JellyfinPath.Length } -Descending | Select-Object -First 1)
                        if ($mapping.Count -eq 0) { continue }
                        $winPath = (($mapping[0].LocalPath + $loc.Substring($mapping[0].JellyfinPath.Length)) -replace '/', '\').TrimEnd('\')
                        $null = $libraryPaths.Add($winPath)
                        if (-not (Test-Path -LiteralPath $winPath -PathType Container)) {
                            $goneRows.Add([pscustomobject]@{
                                Group = ''; Level = $lib.Name
                                Drive = ($mapping[0].JellyfinPath -split '[\\/]' | Select-Object -Last 1)
                                # The Jellyfin path verbatim: this is the string that stands in
                                # the library settings, and the only one findable there. The
                                # Windows path is for Explorer, and neither replaces the other.
                                Folder = $winPath; JellyfinFolder = $loc
                                SubFolders = ''; Videos = ''; Sort1 = 2; IsPlaceholder = $false
                            })
                        }
                    }
                }
            } catch { }

            $State.Total = [Math]::Max($mappings.Count * $baseNames.Count, 1)
            $State.Done = 0

            # Videos only one level below the folder in question - enough to tell "there is
            # media in here" from "empty shell", without walking a whole disk over SMB.
            $videoPattern = '\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg|iso)$'
            $countContents = {
                param($path)
                $subFolders = 0; $videos = 0
                try {
                    foreach ($entry in Get-ChildItem -LiteralPath $path -Force -ErrorAction Stop) {
                        if ($entry.PSIsContainer) {
                            $subFolders++
                            try { $videos += @(Get-ChildItem -LiteralPath $entry.FullName -File -Force -ErrorAction Stop | Where-Object { $_.Name -match $videoPattern }).Count } catch { }
                        }
                        elseif ($entry.Name -match $videoPattern) { $videos++ }
                    }
                } catch { }
                return @{ SubFolders = $subFolders; Videos = $videos }
            }

            # Windows path -> the path Jellyfin would use, i.e. what has to be typed into the
            # library settings to add this folder. Same mapping, the other way round.
            $toJellyfinPath = {
                param($winPath, $map)
                ($map.JellyfinPath.TrimEnd('/') + '/' + $winPath.Substring($map.LocalPath.TrimEnd('\').Length).TrimStart('\')) -replace '\\', '/'
            }

            $rows = New-Object System.Collections.Generic.List[object]
            foreach ($map in $mappings) {
                $driveName = ($map.JellyfinPath -split '[\\/]' | Select-Object -Last 1)
                foreach ($name in $baseNames) {
                    $State.Done++
                    $basePath = (Join-Path $map.LocalPath $name).TrimEnd('\')
                    if (-not (Test-Path -LiteralPath $basePath -PathType Container)) { continue }

                    # Is the base folder itself a library path, or does one sit below it?
                    $isLibraryItself = $libraryPaths.Contains($basePath)
                    $coveredBelow = @($libraryPaths | Where-Object { $_.StartsWith($basePath + '\', [StringComparison]::OrdinalIgnoreCase) })

                    if ($isLibraryItself) { continue }   # whole folder is a library - nothing to report
                    if ($coveredBelow.Count -eq 0) {
                        $counts = & $countContents $basePath
                        $rows.Add([pscustomobject]@{
                            Group = ''; Level = $Lang.LevelBase; Drive = $driveName; Folder = $basePath; JellyfinFolder = (& $toJellyfinPath $basePath $map)
                            SubFolders = [string]$counts.SubFolders; Videos = [string]$counts.Videos; Sort1 = 0; IsPlaceholder = $false
                        })
                        continue
                    }
                    # Partly covered: report the sub-folders (quality levels) nobody watches.
                    try {
                        foreach ($sub in Get-ChildItem -LiteralPath $basePath -Directory -Force -ErrorAction Stop) {
                            $subPath = $sub.FullName.TrimEnd('\')
                            if ($libraryPaths.Contains($subPath)) { continue }
                            if (@($libraryPaths | Where-Object { $_.StartsWith($subPath + '\', [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0) { continue }
                            $counts = & $countContents $subPath
                            $rows.Add([pscustomobject]@{
                                Group = ''; Level = $Lang.LevelQuality; Drive = $driveName; Folder = $subPath; JellyfinFolder = (& $toJellyfinPath $subPath $map)
                                SubFolders = [string]$counts.SubFolders; Videos = [string]$counts.Videos; Sort1 = 1; IsPlaceholder = $false
                            })
                        }
                    } catch { }
                }
            }
            foreach ($row in $goneRows) { $rows.Add($row) }

            # Both categories are always shown, even empty ones: a group that is simply
            # absent looks exactly like a check that was never made. WPF drops empty groups,
            # so an empty category gets ONE placeholder row - and because that row would
            # falsify an ItemCount in the header, the count travels in the group name.
            $onDiskCount = @($rows | Where-Object { $_.Sort1 -lt 2 }).Count
            $goneCount   = @($rows | Where-Object { $_.Sort1 -eq 2 }).Count
            $onDiskTitle = '{0} ({1})' -f $Lang.TabOrphanGroupDisk, $onDiskCount
            $goneTitle   = '{0} ({1})' -f $Lang.TabOrphanGroupLib, $goneCount
            foreach ($row in $rows) { $row.Group = if ($row.Sort1 -lt 2) { $onDiskTitle } else { $goneTitle } }
            if ($onDiskCount -eq 0) {
                $rows.Add([pscustomobject]@{ Group = $onDiskTitle; Level = ''; Drive = ''; Folder = $Lang.TabOrphanEmpty; JellyfinFolder = ''; SubFolders = ''; Videos = ''; Sort1 = 0; IsPlaceholder = $true })
            }
            if ($goneCount -eq 0) {
                $rows.Add([pscustomobject]@{ Group = $goneTitle; Level = ''; Drive = ''; Folder = $Lang.TabOrphanEmpty; JellyfinFolder = ''; SubFolders = ''; Videos = ''; Sort1 = 2; IsPlaceholder = $true })
            }
            @($rows | Sort-Object Sort1, Drive, Folder)
        }

        # Every path the library believes in, held against the disk. The inverse of the
        # Orphan scan, and the check that would have caught every corpse of 2026-07-31:
        # renamed release folders whose old items stayed behind, a series moved to another
        # share, a file lifted out of its season folder.
        #
        # It is not academic. A stale item can take the whole server down with it: on
        # 10.11.x, deleting one during a scan hits the UserData UNIQUE constraint
        # (jellyfin/jellyfin#16120, fixed in v12 only) and the scan aborts - which is how
        # seven Royal Pains season folders stayed out of the library for weeks.
        #
        # Two measurements shaped this, both taken 2026-07-31 against 29.760 items:
        #   - one Test-Path per item would be 29.760 SMB round trips. Grouping by PARENT
        #     directory and listing each parent ONCE brings that down to 8.242 listings,
        #     and folders and files fall out of the same listing - so episodes cost nothing
        #     on top of their season folder.
        #   - over those 8.242 directories COLD: Get-ChildItem 220 s, [IO.Directory] 12,4 s.
        #     Factor 18, and it is PowerShell object construction rather than the network -
        #     a second pass over the same directories took 10,7 s, so SMB caches next to
        #     nothing (factor 1,2) and the cold figure is the real one.
        # Mapping through parallel string[] instead of PSCustomObjects saves another 79 s.
        #
        # End to end in a runspace: ~36 s against an idle server, ~75 s while it was busy
        # serving something else. That is slower than a click feels but far below the two
        # minutes of the Subs scan, and it runs in its own runspace beside the others - so
        # it loads automatically. A warning behind a button is a warning nobody sees.
        #
        # Beware when re-measuring: the first comparison here was rigged without my
        # noticing, because Get-ChildItem ran over the sample FIRST and left the directories
        # warm for [IO.Directory]. It reported factor 33 and a 6,6 s walk, both wrong. One
        # method per process, cold, or the number means nothing.
        $scanStaleScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }

            # Filtered, not just wrapped: @($null) is a ONE-element array holding $null.
            $mappings = @($Extra.Mappings | Where-Object { $null -ne $_ })
            if ($mappings.Count -eq 0) { $State.Total = 1; $State.Done = 1; return @() }
            # Longest prefix first, so a mapping nested inside another one still wins.
            $prefixes = @($mappings | Sort-Object { $_.JellyfinPath.Length } -Descending)

            $State.Total = 3
            $State.Done = 0
            $State.Phase = $Lang.TabStalePhaseFetch

            # Plain assignment, NOT @(Invoke-RestMethod ...) - the call already returns an
            # object and @() would wrap it into a single element.
            # 'Folder' is in that list for a reason. A release that puts every episode in
            # its own sub-folder gives Jellyfin a generic Folder item per episode, and
            # without them the scan reported the dead series but not the twelve dead folders
            # under it - which is what made the removal fail. Measured 2026-08-01 on one
            # stale series: 1 item found without 'Folder', 13 with it.
            # collapseBoxSetItems=false, mirroring StalePathScan. Without it 678 films are
            # replaced by 204 collection folders whose Path points into Jellyfin's own data
            # directory - which is not a media folder, so each would be judged against a disk
            # location it never had.
            $response = Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Series,Season,Episode,Movie,Folder&Fields=Path&Limit=200000&collapseBoxSetItems=false" -Headers $headers -ErrorAction Stop
            # Items without a path are virtual provider entries (the "missing episodes" the
            # first tab is about). They cannot be stale - there is nothing to be stale.
            $items = @($response.Items | Where-Object {
                $_.PSObject.Properties['Path'] -and -not [string]::IsNullOrWhiteSpace($_.Path) })
            $State.Done = 1

            $State.Phase = $Lang.TabStalePhaseMap
            # Parallel arrays rather than objects: 1,7 s instead of 81 s at this size.
            $count = $items.Count
            $winPaths = [string[]]::new($count)
            $parentOf = [string[]]::new($count)
            $leafOf   = [string[]]::new($count)
            for ($n = 0; $n -lt $count; $n++)
            {
                $p = [string]$items[$n].Path
                foreach ($m in $prefixes)
                {
                    if ($p.StartsWith($m.JellyfinPath, [StringComparison]::OrdinalIgnoreCase))
                    {
                        # A path no mapping covers is left at $null and never checked:
                        # Jellyfin's own data directory and mounts outside the shares are
                        # unreachable from here, and calling them gone would be a false alarm.
                        $w = ($m.LocalPath + $p.Substring($m.JellyfinPath.Length)).Replace('/', '\').TrimEnd('\')
                        $winPaths[$n] = $w
                        $parentOf[$n] = [System.IO.Path]::GetDirectoryName($w)
                        $leafOf[$n]   = [System.IO.Path]::GetFileName($w)
                        break
                    }
                }
            }
            $State.Done = 2

            # One listing per distinct parent, names into a case-insensitive set. Windows
            # paths are case-insensitive, and Jellyfin's stored casing does not always match
            # what is on the disk - an ordinal comparison would report healthy items as gone.
            $State.Phase = $Lang.TabStalePhaseDisk
            $byParent = @{}
            for ($n = 0; $n -lt $count; $n++)
            {
                if (-not $parentOf[$n]) { continue }
                if (-not $byParent.ContainsKey($parentOf[$n])) { $byParent[$parentOf[$n]] = [System.Collections.Generic.List[int]]::new() }
                $byParent[$parentOf[$n]].Add($n)
            }

            $goneIdx = [System.Collections.Generic.List[int]]::new()
            foreach ($parent in $byParent.Keys)
            {
                $names = $null
                try
                {
                    $names = New-Object System.Collections.Generic.HashSet[string] ([StringComparer]::OrdinalIgnoreCase)
                    foreach ($e in [System.IO.Directory]::GetFileSystemEntries($parent))
                    {
                        $null = $names.Add([System.IO.Path]::GetFileName($e))
                    }
                }
                catch { $names = $null }   # parent itself is gone, or the share is not reachable
                foreach ($n in $byParent[$parent])
                {
                    if ($null -eq $names -or -not $names.Contains($leafOf[$n])) { $goneIdx.Add($n) }
                }
            }

            # A gone series folder drags its seasons and episodes with it. Reporting all 14
            # would bury the one line that matters, so only the TOPMOST gone path becomes a
            # row and the rest are counted into it.
            $goneSet = New-Object System.Collections.Generic.HashSet[string] ([StringComparer]::OrdinalIgnoreCase)
            foreach ($n in $goneIdx) { $null = $goneSet.Add($winPaths[$n]) }
            $hiddenBelow = @{}
            $tops = [System.Collections.Generic.List[int]]::new()
            foreach ($n in $goneIdx)
            {
                $ancestor = $null
                $walk = [System.IO.Path]::GetDirectoryName($winPaths[$n])
                while ($walk)
                {
                    if ($goneSet.Contains($walk)) { $ancestor = $walk; break }
                    $next = [System.IO.Path]::GetDirectoryName($walk)
                    if ($next -eq $walk) { break }
                    $walk = $next
                }
                if ($ancestor)
                {
                    if (-not $hiddenBelow.ContainsKey($ancestor)) { $hiddenBelow[$ancestor] = [System.Collections.Generic.List[int]]::new() }
                    $hiddenBelow[$ancestor].Add($n)
                }
                else { $tops.Add($n) }
            }

            $rows = [System.Collections.Generic.List[object]]::new()
            foreach ($n in $tops)
            {
                $type = [string]$items[$n].Type
                $isFolder = $type -in @('Series', 'Season')
                $descendants = @()
                if ($hiddenBelow.ContainsKey($winPaths[$n])) { $descendants = @($hiddenBelow[$winPaths[$n]]) }
                $below = $descendants.Count
                $finding = if ($below -gt 0) { $Lang.TabStaleGoneWith -f $type, $below }
                           else { $Lang.TabStaleGone -f $type }
                # Built here, NOT inline below: inside a method call's argument list the
                # parser splits at the comma before -f ever runs, so the operator would see
                # only the first value and throw a FormatException.
                # Sorts the ones that hide the most behind them to the top.
                $sortKey = '{0:D6} {1}' -f (999999 - $below), $type

                # Everything this row stands for, DEEPEST FIRST, the row itself last. That
                # order is what the removal needs: children before their parent, one call
                # each. Deleting the parent in one go would take the children with it in a
                # single batch, which is the exact case that trips #16120 on 10.11.x - and a
                # failed delete mid-scan is what started this whole tab.
                $victims = [System.Collections.Generic.List[object]]::new()
                foreach ($d in ($descendants | Sort-Object { $winPaths[$_].Length } -Descending))
                {
                    $victims.Add([pscustomobject]@{
                        Id = [string]$items[$d].Id; Type = [string]$items[$d].Type
                        Name = [string]$items[$d].Name; Path = [string]$items[$d].Path
                        WinPath = $winPaths[$d] })
                }
                $victims.Add([pscustomobject]@{
                    Id = [string]$items[$n].Id; Type = $type
                    Name = [string]$items[$n].Name; Path = [string]$items[$n].Path
                    WinPath = $winPaths[$n] })

                $rows.Add([pscustomobject]@{
                    Group = ''
                    Series = [string]$items[$n].Name
                    Finding = $finding
                    SortKey = $sortKey
                    # The Jellyfin path, not the Windows one: this is the string that stands
                    # in the database, and the diagnosis translates it back on demand.
                    JellyfinFolder = [string]$items[$n].Path
                    Sort1 = $(if ($isFolder) { 0 } else { 1 })
                    IsPlaceholder = $false
                    # Carried for "Remove from Jellyfin". The WinPath of each is what gets
                    # re-checked against the disk immediately before anything is deleted.
                    Victims = $victims.ToArray()
                })
            }
            $State.Done = 3

            # Both categories always show, even empty ones: a group that is simply absent
            # looks exactly like a check that was never made. WPF drops empty groups, so an
            # empty one gets a placeholder row - and because that row would falsify an
            # ItemCount in the header, the count travels in the group name.
            $folderCount = @($rows | Where-Object { $_.Sort1 -eq 0 }).Count
            $fileCount   = @($rows | Where-Object { $_.Sort1 -eq 1 }).Count
            $folderTitle = $Lang.TabStaleGroupFolder -f $folderCount
            $fileTitle   = $Lang.TabStaleGroupFile -f $fileCount
            foreach ($row in $rows) { $row.Group = if ($row.Sort1 -eq 0) { $folderTitle } else { $fileTitle } }
            # Victims on the placeholders too: under StrictMode a property that is merely
            # absent throws, and the removal handler reads it on whatever is selected.
            if ($folderCount -eq 0) {
                $rows.Add([pscustomobject]@{ Group = $folderTitle; Series = ''; Finding = $Lang.TabStaleEmpty; SortKey = ''; JellyfinFolder = ''; Sort1 = 0; IsPlaceholder = $true; Victims = @() })
            }
            if ($fileCount -eq 0) {
                $rows.Add([pscustomobject]@{ Group = $fileTitle; Series = ''; Finding = $Lang.TabStaleEmpty; SortKey = ''; JellyfinFolder = ''; Sort1 = 1; IsPlaceholder = $true; Victims = @() })
            }
            @($rows | Sort-Object Sort1, SortKey, Series)
        }

        # The server's own errors and warnings. jf-lint asks the API what the library looks
        # like; this asks the server what went wrong while building it - which is a different
        # question, and the only one that catches a scan that died halfway.
        #
        # Measured 2026-07-31: 7 days of server logs are ~30 MB. Fetching is cheap (153 ms
        # for 10 MB), the regex over every line is not (~1,1 s per 10 MB), so a Contains()
        # pre-filter decides first and the regex only ever sees lines that already matched.
        # End to end that comes to 2,5 s for 8 files, against ~4 s without the pre-filter.
        $scanLogScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            $inv = [System.Globalization.CultureInfo]::InvariantCulture

            $days = [int]$Extra.Days
            $logs = Invoke-RestMethod -Uri "$ServerUrl/System/Logs" -Headers $headers -ErrorAction Stop
            # Only the server's own logs. The FFmpeg ones are transcode noise and would
            # drown everything worth reading.
            $cutoff = (Get-Date).AddDays(-$days)
            $wanted = @($logs |
                Where-Object { $_.Name -like 'jellyfin*.log' } |
                Where-Object { [datetime]$_.DateModified -ge $cutoff } |
                Sort-Object { [datetime]$_.DateModified } -Descending)

            $State.Total = [Math]::Max($wanted.Count, 1)
            $State.Done = 0
            if ($wanted.Count -eq 0)
            {
                $State.Done = 1
                $title = $Lang.TabLogGroupErr -f 0
                return @([pscustomobject]@{ Group = $title; Series = ''; Finding = $Lang.TabLogEmpty; SortKey = ''; JellyfinFolder = ''; Sort1 = 0; IsPlaceholder = $true })
            }

            # Serilog's default layout: [<timestamp>] [<level>] [<thread>] <source>: <message>
            $rx = [regex]::new('^\[(?<ts>[^\]]+)\]\s+\[(?<lvl>ERR|WRN)\]\s+(?<rest>.*)$', 'Compiled')
            # Jellyfin quotes paths, so the row can carry one and double-click can open it.
            $rxPath = [regex]::new('"(?<p>(?:/|[A-Za-z]:\\|\\\\)[^"]+)"', 'Compiled')

            $hits = [System.Collections.Generic.List[object]]::new()
            foreach ($f in $wanted)
            {
                $State.Phase = $Lang.TabLogPhase -f $f.Name
                $text = $null
                try { $text = Invoke-RestMethod -Uri "$ServerUrl/System/Logs/Log?name=$([uri]::EscapeDataString($f.Name))" -Headers $headers -ErrorAction Stop }
                catch { $State.Done++; continue }
                if (-not $text) { $State.Done++; continue }

                foreach ($line in ($text -split "`r?`n"))
                {
                    # The cheap test first. A regex over all 92.000 lines of a 10 MB file
                    # costs about a second; this costs almost nothing and rejects 99,9 %.
                    if (-not ($line.Contains('] [ERR] ') -or $line.Contains('] [WRN] '))) { continue }
                    $m = $rx.Match($line)
                    if (-not $m.Success) { continue }
                    $rest = $m.Groups['rest'].Value
                    $pm = $rxPath.Match($rest)
                    $hits.Add([pscustomobject]@{
                        Level = $m.Groups['lvl'].Value
                        Ts    = $m.Groups['ts'].Value
                        Msg   = $rest
                        Path  = $(if ($pm.Success) { $pm.Groups['p'].Value } else { '' })
                    })
                }
                $State.Done++
            }

            # The same message repeats hundreds of times - once per item of a failed scan.
            # Collapsing on the message with its variable parts blanked turns that into one
            # row with a count, which is the difference between a readable tab and a dump.
            $rows = [System.Collections.Generic.List[object]]::new()
            $groups = $hits | Group-Object { $_.Level + '|' + (($_.Msg -replace '"[^"]*"', '"*"') -replace '\d+', '#') }
            foreach ($g in $groups)
            {
                $newest = @($g.Group | Sort-Object Ts -Descending)[0]
                $isErr = $newest.Level -eq 'ERR'
                # Timestamp shortened to the minute: the seconds of one sample out of 400
                # occurrences pretend to a precision that is not there.
                $when = $newest.Ts
                if ($when.Length -ge 16) { $when = $when.Substring(0, 16) }
                $count = $g.Count
                # Both built here, NOT inline below: inside a method call's argument list the
                # parser splits at the comma before -f ever runs, so the operator would see
                # only the first value and throw a FormatException.
                $label = if ($count -gt 1) { '{0}  ({1}x)' -f $when, $count } else { $when }
                # Most frequent first, then newest - a message seen 400 times is the one
                # that broke something.
                $sortKey = '{0:D6} {1}' -f (999999 - $count), $newest.Ts
                $rows.Add([pscustomobject]@{
                    Group = ''
                    Series = $label
                    # The newest occurrence verbatim, not the collapsed pattern: the pattern
                    # is for grouping, the real line is what one has to act on.
                    Finding = $newest.Msg
                    SortKey = $sortKey
                    JellyfinFolder = $newest.Path
                    Sort1 = $(if ($isErr) { 0 } else { 1 })
                    IsPlaceholder = $false
                })
            }

            $errCount  = @($rows | Where-Object { $_.Sort1 -eq 0 }).Count
            $warnCount = @($rows | Where-Object { $_.Sort1 -eq 1 }).Count
            $errTitle  = $Lang.TabLogGroupErr -f $errCount
            $warnTitle = $Lang.TabLogGroupWarn -f $warnCount
            foreach ($row in $rows) { $row.Group = if ($row.Sort1 -eq 0) { $errTitle } else { $warnTitle } }
            if ($errCount -eq 0) {
                $rows.Add([pscustomobject]@{ Group = $errTitle; Series = ''; Finding = $Lang.TabLogEmpty; SortKey = ''; JellyfinFolder = ''; Sort1 = 0; IsPlaceholder = $true })
            }
            if ($warnCount -eq 0) {
                $rows.Add([pscustomobject]@{ Group = $warnTitle; Series = ''; Finding = $Lang.TabLogEmpty; SortKey = ''; JellyfinFolder = ''; Sort1 = 1; IsPlaceholder = $true })
            }
            # Finding as the third key, and it is not decoration: two distinct messages can
            # share a repeat count AND a timestamp to the millisecond - two database errors
            # logged in the same instant did - and Sort-Object is not a stable sort, so the
            # pair came out in a different order on every run. The C# port's OrderBy IS
            # stable, so the two disagreed on exactly those rows and on nothing else.
            @($rows | Sort-Object Sort1, SortKey, Finding)
        }

        # ---- One scan pipeline for every tab ----
        # Per scan: its scriptblock, its thread-safe progress state, the tab header to label,
        # and - while it runs - its runspace and handle. Driving everything from one table is
        # what makes the initial load, "Aktualisieren" and "Tab aktualisieren" the SAME code
        # path; the window never closes to reload.
        #
        # Keyed by NAME, not by position. Nothing outside this table knows in which order the
        # tabs sit, so moving a tab changes nothing here. TabKeys says which tabs a scan
        # fills - usually one, but the Layout scan fills three, because all three questions
        # come out of the same pass over the library and fetching it three times would be
        # absurd. The header and the label come from $script:tab_ui via those keys, so there
        # is no second copy of either to keep in step.
        # Two questions, one pass: which episode numbers are covered by more than one file,
        # and which movie identities are carried by more than one file. Same shape as the
        # Layout scan - the plugin answers both, and whatever it cannot answer is computed
        # here from plain HTTP.
        $scanDuplicatesScript = {
            param($ServerUrl, $ApiKey, $UserId, $State, $Extra, $Lang)
            Set-StrictMode -Version Latest
            $ErrorActionPreference = 'Stop'
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            $State.Total = -1

            $kinds = 'DuplicateEpisode', 'DuplicateMovie'
            $found = @{}
            $fallbacks = [System.Collections.Generic.List[object]]::new()
            $State.Fallbacks = @()
            foreach ($kind in $kinds)
            {
                $reason = $null
                foreach ($route in "${kind}DB", $kind)
                {
                    try
                    {
                        $body = (Invoke-WebRequest -Uri "$ServerUrl/JFLint/$route" -Headers $headers).Content
                        $found[$kind] = @($body | ConvertFrom-Json)
                        if ($route -eq $kind) { $fallbacks.Add([pscustomobject]@{ Kind = $kind; Stage = 2; Reason = $reason }) }
                        break
                    }
                    catch
                    {
                        $status = if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
                        if ($status -eq 401 -or $status -eq 403) { throw }
                        $reason = if ($status) { "HTTP $status" } else { $_.Exception.GetType().Name }
                    }
                }
                if (-not $found.ContainsKey($kind)) { $fallbacks.Add([pscustomobject]@{ Kind = $kind; Stage = 3; Reason = $reason }) }
            }
            $State.Fallbacks = @($fallbacks)

            $fill = {
                param($items, $names)
                @($items | ForEach-Object {
                    foreach ($f in $names) { if (-not $_.PSObject.Properties[$f]) { $_ | Add-Member -NotePropertyName $f -NotePropertyValue $null } }
                    $_
                })
            }

            # ---- stage 3, episodes -------------------------------------------------
            # The RIGHT key is SeriesPresentationUniqueKey - that is what Jellyfin merges
            # a multi-folder series on. It is a column on BaseItemEntity and is NOT in
            # BaseItemDto, so no HTTP query can reach it (measured: requesting it returned
            # the field on 0 of 25,693 episodes while SeriesName in the same query came
            # back on all of them). Grouping on SeriesId instead is not a lesser
            # approximation, it is the wrong answer: queried over HTTP every folder of a
            # series is its own Series item, so a duplicate spread over two folders lands
            # in two buckets and vanishes. Measured on the live server: 67 findings by
            # SeriesId against ~768 by name, and Death Note - the case that prompted all
            # this - was missing entirely from the first.
            # A user-scoped query does not help either: same 67, and 43 s instead of 19.
            # So the fallback groups by NAME and says so. Two distinct series sharing a
            # title (the user has two called ONE PIECE) can produce a false positive here;
            # that is the price of stage 3 and the reason the plugin route exists.
            if (-not $found.ContainsKey('DuplicateEpisode'))
            {
                $State.Phase = $Lang.PhaseRows
                $eps = @((Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Episode&Fields=Path,SeriesName,Width,Height&EnableImages=false&Limit=200000" -Headers $headers).Items)
                $eps = & $fill $eps @('Id', 'Name', 'Path', 'SeriesName', 'IndexNumber', 'ParentIndexNumber', 'Width', 'Height')
                $State.Total = [Math]::Max($eps.Count, 1); $State.Done = $State.Total
                $real = @($eps | Where-Object { $_.Path -and $null -ne $_.IndexNumber })
                $found['DuplicateEpisode'] = @(
                    $real | Group-Object { '{0}|{1}|{2}' -f $_.SeriesName, $_.ParentIndexNumber, $_.IndexNumber } |
                        Where-Object { $_.Count -gt 1 } | ForEach-Object {
                            foreach ($e in $_.Group)
                            {
                                [pscustomobject]@{
                                    SeriesName = [string]$e.SeriesName; SeriesKey = [string]$e.SeriesName
                                    SeasonNumber = $e.ParentIndexNumber; EpisodeNumber = $e.IndexNumber
                                    Name = [string]$e.Name; Path = [string]$e.Path
                                    Size = $null; Width = $e.Width; Height = $e.Height
                                }
                            }
                        })
            }

            # ---- stage 3, movies ---------------------------------------------------
            # Identity is the provider id, never name+year: the user owns distinct films
            # that share a title, and a false positive costs more here than a miss.
            # PrimaryVersionId would say which copies are already linked as alternate
            # versions - it is a column on BaseItemEntity and, like the key above, absent
            # from BaseItemDto. Over HTTP that distinction is simply not available.
            if (-not $found.ContainsKey('DuplicateMovie'))
            {
                $State.Phase = $Lang.PhaseRows
                # With a user, mirroring DuplicatesScan.MoviesOverHttp. Without one the query
                # answers with 1667 films instead of 2345 and 204 BoxSet folders in their
                # place - and a duplicate needs BOTH copies present to be seen at all, so the
                # loss is squared: the C# side measured 45 identity groups instead of 101 and
                # 92 films instead of 216 before it was corrected.
                $dupQuery = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Path,ProviderIds,Width,Height&EnableImages=false&Limit=200000"
                if ($UserId) { $dupQuery += "&userId=$UserId" }
                $dupResponse = Invoke-RestMethod -Uri $dupQuery -Headers $headers
                $mv = @($dupResponse.Items)
                $mv = & $fill $mv @('Id', 'Name', 'Path', 'ProductionYear', 'ProviderIds', 'Width', 'Height')
                $real = @($mv | Where-Object { $_.Path })
                $key = {
                    param($m)
                    if ($null -eq $m.ProviderIds) { return $null }
                    $p = $m.ProviderIds.PSObject.Properties
                    if ($p['Tmdb']) { return "Tmdb:$($p['Tmdb'].Value)" }
                    if ($p['Imdb']) { return "Imdb:$($p['Imdb'].Value)" }
                    return $null
                }
                $found['DuplicateMovie'] = @(
                    $real | Where-Object { & $key $_ } | Group-Object { & $key $_ } |
                        Where-Object { $_.Count -gt 1 } | ForEach-Object {
                            $k = $_.Name
                            foreach ($m in $_.Group)
                            {
                                [pscustomobject]@{
                                    Name = [string]$m.Name; ProductionYear = $m.ProductionYear
                                    IdentityKey = $k; Path = [string]$m.Path
                                    Size = $null; Width = $m.Width; Height = $m.Height
                                }
                            }
                        })
            }

            # ---- one shape, whatever answered --------------------------------------
            # The three stages do NOT return the same fields, and until 2026-08-02 the row
            # code below simply assumed they did. It read $f.GroupSize, which stage 3 sets
            # itself - so the tab worked perfectly until the plugin was installed and the
            # fast route started answering, at which point every run died with "The property
            # 'GroupSize' cannot be found on this object". The fast path had never been run
            # end to end against a real plugin response.
            #
            # So: fill what the plugin does not send, and DERIVE the group size here instead
            # of trusting any stage to supply it. Deriving is also simply better - the count
            # is a property of the result set, and one place that computes it cannot
            # disagree with another.
            $found['DuplicateEpisode'] = & $fill $found['DuplicateEpisode'] @('SeriesName', 'SeriesKey', 'SeasonNumber', 'EpisodeNumber', 'Name', 'Path', 'Size', 'Width', 'Height')
            $found['DuplicateMovie']   = & $fill $found['DuplicateMovie']   @('Name', 'ProductionYear', 'IdentityKey', 'Path', 'Size', 'Width', 'Height', 'PrimaryVersionId')

            $epKey = { param($f) '{0}|{1}|{2}' -f $f.SeriesKey, $f.SeasonNumber, $f.EpisodeNumber }
            $epSize = @{}
            foreach ($f in $found['DuplicateEpisode']) { $k = & $epKey $f; $epSize[$k] = [int]$epSize[$k] + 1 }
            $mvSize = @{}
            foreach ($f in $found['DuplicateMovie']) { $k = [string]$f.IdentityKey; $mvSize[$k] = [int]$mvSize[$k] + 1 }

            # ---- rows --------------------------------------------------------------
            $rows = [System.Collections.Generic.List[object]]::new()
            # Shade alternates per GROUP, not per row: the copies of one episode share a
            # background, so which rows belong together is visible without reading the
            # numbers. Zebra striping per row would say the opposite of what is true here.
            $add = {
                param($tabKey, $group, $series, $finding, $path, $sortKey = 0, [bool]$shade = $false)
                $rows.Add([pscustomobject]@{
                    TabKey = $tabKey; Group = $group; Series = $series; Finding = $finding
                    SortKey = [int]$sortKey; JellyfinFolder = $path; IsPlaceholder = $false
                    Removable = $false; Victims = @(); Shade = $shade })
            }
            # Size and resolution are what decide which copy goes, so they belong in the
            # finding rather than behind a double-click. Invariant formatting: this string
            # is compared and sorted, not just read.
            $inv = [System.Globalization.CultureInfo]::InvariantCulture
            $detail = {
                param($item)
                $bits = @()
                if ($item.Width -and $item.Height) { $bits += '{0}x{1}' -f $item.Width, $item.Height }
                if ($item.Size) { $bits += '{0} MB' -f ([math]::Round($item.Size / 1MB)).ToString($inv) }
                if ($bits.Count -eq 0) { $bits += (Split-Path $item.Path -Leaf) }
                $bits -join ' · '
            }

            $perSeries = {
                param($findings, [string]$prop)
                $c = @{}
                foreach ($f in $findings) { $c[[string]$f.$prop] = [int]$c[[string]$f.$prop] + 1 }
                $c
            }
            # Count GROUPS per series, not rows: "3 episodes with copies" is the number that
            # means something, and every row of a group would otherwise count again.
            #
            # Counted per NAME AND group, not by attributing each group to one name, because
            # a group can carry two names. Measured 2026-08-02: 12 of 701 groups hold both
            # "Angeloid" and "Heaven's Lost Property the Movie: The Angeloid of Clockwork" -
            # one series to Jellyfin (same SeriesKey), two names on the two folder items.
            # Attributing the group to a single name left the rows carrying the other one
            # looking up a name that was not in the table, and -f renders a missing value as
            # nothing at all: the header read "Angeloid —  episode(s) with copies".
            $epPer = @{}
            $epSeen = @{}
            foreach ($f in $found['DuplicateEpisode'])
            {
                $n = [string]$f.SeriesName
                $mark = '{0}|{1}' -f $n, (& $epKey $f)
                if ($epSeen.ContainsKey($mark)) { continue }
                $epSeen[$mark] = $true
                $epPer[$n] = [int]$epPer[$n] + 1
            }

            $lastKey = $null; $shade = $false; $copy = 0
            foreach ($f in @($found['DuplicateEpisode'] | Sort-Object SeriesName, SeasonNumber, EpisodeNumber, Path))
            {
                $key = & $epKey $f
                if ($key -ne $lastKey) { $shade = -not $shade; $copy = 0; $lastKey = $key }
                $copy++
                $season = if ($null -ne $f.SeasonNumber) { ([int]$f.SeasonNumber).ToString('d2', $inv) } else { '??' }
                $ep     = if ($null -ne $f.EpisodeNumber) { ([int]$f.EpisodeNumber).ToString('d2', $inv) } else { '??' }
                & $add 'DupEpisode' ($Lang.TabDupEpisodeGroup -f $f.SeriesName, $epPer[[string]$f.SeriesName]) `
                    $f.SeriesName ($Lang.TabDupEpisodeFinding -f $season, $ep, $copy, $epSize[$key], (& $detail $f)) `
                    $f.Path ([int]$f.SeasonNumber * 1000 + [int]$f.EpisodeNumber) $shade
            }

            # The group header is keyed on the IDENTITY, never on the name. In the most
            # interesting case the names differ - four separate Ghost in the Shell films
            # matched to one TMDB id - and a name-keyed header splits exactly the group
            # that needed to be seen whole. Measured: "Delete Teil 1" and "Teil 2" came out
            # as two groups of one instead of one group of two.
            $movieLabel = @{}
            foreach ($f in @($found['DuplicateMovie'] | Sort-Object Name))
            {
                if (-not $movieLabel.ContainsKey([string]$f.IdentityKey))
                {
                    $movieLabel[[string]$f.IdentityKey] = $Lang.TabDupMovieGroup -f $f.Name, $mvSize[[string]$f.IdentityKey]
                }
            }
            # No shade here: a movie group is exactly one identity, so every row in it
            # already belongs together and the grid has no style bound to it.
            foreach ($f in @($found['DuplicateMovie'] | Sort-Object IdentityKey, Name, Path))
            {
                # A copy already linked as an alternate version is a settled decision, not
                # a finding - marked rather than hidden, so the group still adds up.
                $mark = if ($f.PrimaryVersionId) { ' — ' + $Lang.TabDupMovieLinked } else { '' }
                & $add 'DupMovie' $movieLabel[[string]$f.IdentityKey] `
                    $f.Name (($Lang.TabDupMovieFinding -f (& $detail $f), $f.IdentityKey) + $mark) $f.Path 0
            }

            $placeholder = {
                param($tabKey, $text)
                $rows.Add([pscustomobject]@{ TabKey = $tabKey; Group = $text; Series = $text
                    Finding = ''; SortKey = 0; JellyfinFolder = ''; IsPlaceholder = $true
                    Removable = $false; Victims = @(); Shade = $false })
            }
            if (-not @($rows | Where-Object { $_.TabKey -eq 'DupEpisode' }).Count) { & $placeholder 'DupEpisode' $Lang.TabDupEpisodeEmpty }
            if (-not @($rows | Where-Object { $_.TabKey -eq 'DupMovie' }).Count)   { & $placeholder 'DupMovie'   $Lang.TabDupMovieEmpty }

            if ($State.Total -lt 0) { $State.Total = 1; $State.Done = 1 }
            # Plain @($rows), like every other scan: the comma form survives the pipeline
            # but the callers wrap the result in @() again, and the array then collapses to
            # a single element. Measured - the check script counted 1 row instead of 1,988.
            @($rows)
        }

        $script:scans = [ordered]@{
            Missing   = @{ Script = $scanMissingScript;    State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = $IncludeSpecials; TabKeys = @('Missing') }
            Unknown   = @{ Script = $scanEpisodesScript;   State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = $null;            TabKeys = @('Unknown') }
            Extras    = @{ Script = $scanExtrasScript;     State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = $null;            TabKeys = @('Extras') }
            Mismatch  = @{ Script = $scanMismatchScript;   State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = $null;            TabKeys = @('Mismatch') }
            NoId      = @{ Script = $scanNoIdScript;       State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = $null;            TabKeys = @('NoId') }
            Orphan    = @{ Script = $scanOrphanDirsScript; State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = @{ Mappings = $PathMappings; BaseFolders = $MediaFolders }; TabKeys = @('Orphan') }
            Layout    = @{ Script = $scanLayoutScript;     State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = $null;            TabKeys = @('Layout', 'DupSeason', 'DeadEnd') }
            # Two tabs from one pass, like Layout. With the plugin this is milliseconds;
            # without it, one read of the episodes and one of the movies - ~19 s measured,
            # in the same range as the other automatic scans, so it loads on its own.
            Duplicates = @{ Script = $scanDuplicatesScript; State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = $null; TabKeys = @('DupEpisode', 'DupMovie') }
            # NOT in any automatic start list: it walks every library root over SMB and takes
            # about two minutes. The "check folders" button on the Subtitles tab starts it.
            SubsFolders = @{ Script = $scanSubsScript;     State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = @{ Mappings = $PathMappings; BaseFolders = $MediaFolders }; TabKeys = @('Subs') }
            # Touches the disk like SubsFolders, but only the parent directory of each item
            # instead of walking whole shares: ~18 s measured, so it loads automatically.
            # A warning nobody clicks is a warning nobody sees.
            Stale     = @{ Script = $scanStaleScript;     State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = @{ Mappings = $PathMappings }; TabKeys = @('Stale') }
            # NOT automatic: 7 days of logs are ~30 MB over HTTP, and a log is something one
            # goes and looks at. The button on the tab starts it.
            LogErrors = @{ Script = $scanLogScript;       State = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null }); Extra = @{ Days = 7 }; TabKeys = @('Log') }
        }
        # Every tab a scan owns, as $script:tab_ui entries - so a caller gets the TabItem and
        # the label key together and cannot pick up one without the other.
        $scan_tabs = { param([string]$key) @($script:scans[$key].TabKeys | ForEach-Object { $script:tab_ui[$_] }) }
        # Every tab must be fed by exactly one scan. A tab missing from every TabKeys list
        # would simply never fill and say "loading…" for ever, which is the sort of fault
        # that survives a whole session unnoticed.
        $tabsWithScan = @($script:scans.Values | ForEach-Object { $_.TabKeys } | Sort-Object -Unique)
        $tabsWithout = @($script:tab_ui.Keys | Where-Object { $_ -notin $tabsWithScan })
        if ($tabsWithout.Count) { throw "no scan fills these tabs: $($tabsWithout -join ', ')" }

        # Every entry gets its full shape up front, including the fields only a running scan
        # fills. $s.Handle on an entry that was never started is a StrictMode violation, and
        # while this runspace had no $ErrorActionPreference = 'Stop' that was merely a silent
        # $null - the timer loop below leaned on it. With 'Stop' it throws, and an exception
        # in a DispatcherTimer tick ends the process. Same principle as the config class:
        # declare everything, including what is not set yet.
        foreach ($k in $script:scans.Keys)
        {
            $entry = $script:scans[$k]
            foreach ($f in 'Handle', 'Ps', 'Rs', 'Started') { if (-not $entry.ContainsKey($f)) { $entry[$f] = $null } }
            if (-not $entry.ContainsKey('Bound')) { $entry['Bound'] = $false }
            # The same rule one level down: a scan that died before its first line never
            # set these, and reading one under StrictMode is an error, not a $null.
            foreach ($f in 'WarnKey', 'WarnArg') { if (-not $entry.State.ContainsKey($f)) { $entry.State[$f] = $null } }
            if (-not $entry.State.ContainsKey('Fallbacks')) { $entry.State['Fallbacks'] = @() }
        }

        # Which SCAN the tab in front belongs to. Two steps, because they are two questions
        # now: which tab is selected, and which scan fills it. Nothing below depends on the
        # order of the tabs - selecting any of the three tabs the Layout scan feeds gives
        # 'Layout', so "refresh tab" re-runs that one scan and all three refill.
        $selected_tab_key = {
            $sel = $tabs.SelectedItem
            $tabKey = $null
            foreach ($k in $script:tab_ui.Keys) { if ($script:tab_ui[$k].Tab -eq $sel) { $tabKey = $k; break } }
            if (-not $tabKey) { return $null }
            foreach ($k in $script:scans.Keys) { if ($script:scans[$k].TabKeys -contains $tabKey) { return $k } }
            return $null
        }
        # The tabs whose rows are single FILES (Path + Folder), as opposed to the missing-
        # episodes tab, whose rows are virtual episodes, and the findings tabs, whose rows are
        # library-level. The toolbar buttons branch on this, not on a tab number.
        $file_tab_keys = @('Unknown', 'Extras', 'Mismatch', 'NoId', 'Orphan')
        # Everything that loads by itself - every scan except the one that needs the disk.
        # Derived rather than written out, so a scan added later cannot be left out of the
        # initial load by accident. The ORDER is a choice, not the tab order: Missing first
        # because it is the tab you look at, Orphan second because it needs SMB and profits
        # from starting early, then whatever else there is.
        $script:auto_scans = @(
            'Missing', 'Orphan'
            $script:scans.Keys | Where-Object { $_ -notin @('Missing', 'Orphan', 'SubsFolders', 'LogErrors') }
        )

        # Bind one finished scan's rows. ALWAYS assign ItemsSource BEFORE sorting: replacing
        # an already-bound ItemsSource makes the DataGrid discard the incoming view's
        # SortDescriptions, so sorting first silently loses the order on every refresh.
        # The findings tabs bind identically, so this is one routine rather than one
        # near-identical branch each. Grid, header and label all come out of $script:tab_ui via
        # the tab key, so none of them can end up wired to a different tab than the rows.
        # Returns the view, because the search box's TextChanged handler needs to refresh it.
        $bind_finding_tab = {
            param([string]$tabKey, $rows, $filter)
            $e = $script:tab_ui[$tabKey]
            $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView(@($rows))
            $view.Filter = $filter
            $e.Grid.ItemsSource = $view
            # Bind flat first, group after - the DataGrid sizes its columns on realized rows.
            $e.Grid.UpdateLayout()
            $view.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('Group'))
            # Placeholder rows only exist so an empty group keeps its header; they are not
            # findings and must not inflate the count.
            $e.Tab.Header = '{0} ({1})' -f $Lang[$e.LabelKey], @($rows | Where-Object { -not $_.IsPlaceholder }).Count
            $view
        }

        $bind_scan = {
            param([string]$key, $rows)
            switch ($key)
            {
                'Missing' {
                    $script:view_missing = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
                    $script:view_missing.Filter = $missingFilter
                    $grid_missing.ItemsSource = $script:view_missing
                    & $apply_sort_missing
                    $tab_missing.Header = '{0} ({1})' -f $Lang.TabMissingHeader, $rows.Count
                    # Column widths only compute once the DataGrid has realized data rows, and
                    # with the groups collapsed there are none - every column would collapse to
                    # its minimum. So bind FLAT above, force ONE synchronous layout pass to
                    # realize the rows and measure the columns, and only then group.
                    # UpdateLayout is deterministic; deferring the grouping to a ContextIdle
                    # callback left it at the mercy of dispatcher priorities, and a tab that
                    # silently stays ungrouped is far worse than columns at their MinWidth.
                    $grid_missing.UpdateLayout()
                    $defer = $script:view_missing.DeferRefresh()
                    try
                    {
                        $script:view_missing.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('SeriesLabel'))
                        $script:view_missing.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('SeasonLabel'))
                    }
                    finally { $defer.Dispose() }
                }
                'Unknown' {
                    $script:view_unknown = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
                    $script:view_unknown.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('SeriesLabel'))
                    $script:view_unknown.Filter = $unknownFilter
                    $grid_unknown.ItemsSource = $script:view_unknown
                    & $apply_sort_unknown
                    $tab_unknown.Header = '{0} ({1})' -f $Lang.TabUnknownHeader, $rows.Count
                    # Say it out loud when the fast route was not available. The rows are the
                    # same either way, so nothing here looks wrong - only the clock would
                    # have told, and nobody times a tab they are not waiting for.
                    $warnKey = $script:scans['Unknown'].State.WarnKey
                    if ($warnKey)
                    {
                        $warn_unknown.Text = $Lang[$warnKey] -f $script:scans['Unknown'].State.WarnArg
                        $warn_unknown.Visibility = 'Visible'
                        # ...and on the console too, in colour, so a run started from a
                        # .cmd shows it without anyone having to notice a grey banner.
                        Write-FallbackLines @([pscustomobject]@{
                            Kind   = 'EpisodesWithoutSeason'
                            Stage  = if ($warnKey -eq 'TabUnknownWarnLib') { 2 } else { 3 }
                            Reason = $script:scans['Unknown'].State.WarnArg })
                    }
                    else { $warn_unknown.Visibility = 'Collapsed' }
                }
                'Extras' {
                    $script:view_extras = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
                    $script:view_extras.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('SeriesLabel'))
                    $script:view_extras.Filter = $extrasFilter
                    $grid_extras.ItemsSource = $script:view_extras
                    & $apply_sort_extras
                    $tab_extras.Header = '{0} ({1})' -f $Lang.TabExtrasHeader, $rows.Count
                }
                'Mismatch' {
                    # Flat lists (no grouping) - split into "to check" / "OK" and bound there.
                    $script:mmAll = $rows
                    & $rebuild_mismatch
                }
                'NoId' {
                    # Flat list, no grouping: the DataGrid's own column headers sort it.
                    $script:view_noid = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
                    $script:view_noid.Filter = $noIdFilter
                    $grid_noid.ItemsSource = $script:view_noid
                    $tab_noid.Header = '{0} ({1})' -f $Lang.TabNoIdHeader, $rows.Count
                }
                'Orphan' {
                    # Two groups: folders Jellyfin cannot see, then library paths that are
                    # gone. Bind BEFORE grouping, same reason as tab 1 - the DataGrid needs
                    # realized rows to measure its columns, and both groups start expanded.
                    $script:view_orphan = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
                    $script:view_orphan.Filter = $orphanFilter
                    $grid_orphan.ItemsSource = $script:view_orphan
                    $grid_orphan.UpdateLayout()
                    $script:view_orphan.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('Group'))
                    # Placeholder rows exist so an empty group still shows a header - they
                    # are not findings and must not inflate the tab's count.
                    $tab_orphan.Header = '{0} ({1})' -f $Lang.TabOrphanHeader, @($rows | Where-Object { -not $_.IsPlaceholder }).Count
                }
                # ONE scan, THREE tabs. Each row says which tab it belongs to, so the split
                # is a filter on TabKey rather than three scans over the same data.
                'Layout' {
                    $all = @($rows)
                    $script:view_layout    = & $bind_finding_tab 'Layout'    @($all | Where-Object { $_.TabKey -eq 'Layout' })    $layoutFilter
                    $script:view_dupseason = & $bind_finding_tab 'DupSeason' @($all | Where-Object { $_.TabKey -eq 'DupSeason' }) $dupSeasonFilter
                    $script:view_deadend   = & $bind_finding_tab 'DeadEnd'   @($all | Where-Object { $_.TabKey -eq 'DeadEnd' })   $deadEndFilter
                    # One line per check that had to drop a stage. Silence means all five
                    # came off the database route, which is the only outcome not worth
                    # saying anything about.
                    Write-FallbackLines $script:scans['Layout'].State.Fallbacks
                }
                # Same shape as Layout: one scan, two tabs, split by TabKey.
                'Duplicates' {
                    $all = @($rows)
                    $script:view_dupepisode = & $bind_finding_tab 'DupEpisode' @($all | Where-Object { $_.TabKey -eq 'DupEpisode' }) $dupEpisodeFilter
                    $script:view_dupmovie   = & $bind_finding_tab 'DupMovie'   @($all | Where-Object { $_.TabKey -eq 'DupMovie' })   $dupMovieFilter
                    Write-FallbackLines $script:scans['Duplicates'].State.Fallbacks
                }
                'SubsFolders' {
                    $script:view_subs = & $bind_finding_tab 'Subs' @($rows) $subsFilter
                    $btn_scan_folders.IsEnabled = $true
                }
                'Stale' {
                    $script:view_stale = & $bind_finding_tab 'Stale' @($rows) $staleFilter
                }
                'LogErrors' {
                    $script:view_log = & $bind_finding_tab 'Log' @($rows) $logFilter
                    $btn_scan_log.IsEnabled = $true
                }
            }
            & $update_title
        }

        # (Re)start the scans named by key. A run still in flight for that tab is stopped
        # first, so hammering the refresh button cannot leave two runspaces racing to bind
        # the same grid.
        # Start ONE scan in its own runspace. Split out of $start_scans so -SequentialScans
        # can start the next one from the timer, using exactly the same code path.
        $start_one_scan = {
            param([string]$key)
            $s = $script:scans[$key]
            try { if ($s.Ps) { $s.Ps.Stop(); $s.Ps.Dispose(); $s.Rs.Close() } } catch { }
            $s.State.Done = 0
            $s.State.Total = -1
            $s.State.Phase = $null
            # Cleared too, or a refresh that goes well still prints the previous run's
            # warnings and the plugin looks broken when it is not.
            $s.State.Fallbacks = @()
            $s.State.WarnKey = $null
            $s.State.WarnArg = $null
            $s.Bound = $false
            foreach ($e in & $scan_tabs $key) { $e.Tab.Header = '{0} ({1})' -f $Lang[$e.LabelKey], $Lang.Loading }
            $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'MTA'; $rs.Open()
            $ps = [powershell]::Create(); $ps.Runspace = $rs
            $null = $ps.AddScript($s.Script).AddArgument($ServerUrl).AddArgument($ApiKey).AddArgument($UserId).AddArgument($s.State).AddArgument($s.Extra).AddArgument($Lang)
            $s.Rs = $rs
            $s.Ps = $ps
            $s.Started = [datetime]::Now
            $s.Handle = $ps.BeginInvoke()
            # Timing goes to the CONSOLE, not the window: it answers "did they really run
            # side by side, and which one is the slow one" - a question one asks while
            # watching the tool work, and the answer must survive being pasted into a report.
            # The -f expression is built OUTSIDE the try, and it has to be: inside a method
            # call PowerShell splits the argument list on commas BEFORE the operator runs, so
            # WriteLine("… {0} {1} {2}" -f $a, $b, $c) hands WriteLine three arguments and the
            # -f only ever sees $a - a FormatException that the catch then swallowed. Keeping
            # the formatting out here makes a broken format loud; the try only covers the one
            # case worth ignoring, a run with no console attached.
            $line = "scan '{0}' started {1:HH:mm:ss.fff}" -f $key, $s.Started
            Write-JfLine 'info' $line
        }

        $start_scans = {
            param([string[]]$keys)
            if ($SequentialScans -and $keys.Count -gt 1)
            {
                # One at a time, in the given order: the next one starts when the previous
                # has bound (see the timer). Slower in total, but each scan then has the
                # server to itself - which is what makes the printed times comparable.
                $script:scan_queue = [System.Collections.Generic.Queue[string]]::new()
                foreach ($k in $keys)
                {
                    $script:scans[$k].Bound = $false
                    foreach ($e in & $scan_tabs $k) { $e.Tab.Header = '{0} ({1})' -f $Lang[$e.LabelKey], $Lang.Loading }
                    $script:scan_queue.Enqueue($k)
                }
                & $start_one_scan $script:scan_queue.Dequeue()
            }
            else
            {
                $script:scan_queue = $null
                foreach ($k in $keys) { & $start_one_scan $k }
            }
            # Deliberately NOT refreshed on every timer tick: the title follows the tab
            # headers, and their percentage churns five times a second. It is updated when
            # the content actually changes - a scan starting, a scan binding, a row moved
            # to the "checked & OK" list.
            & $update_title
            $scan_timer.Start()
        }

        # One timer polls every running scan; each tab shows its own percentage and binds as
        # soon as its own scan returns, so a slow tab never holds up a fast one.
        $scan_timer = [System.Windows.Threading.DispatcherTimer]::new()
        $scan_timer.Interval = [TimeSpan]::FromMilliseconds(200)
        $scan_timer.Add_Tick({
            $running = $false
            foreach ($key in @($script:scans.Keys))
            {
                $s = $script:scans[$key]
                if (-not $s.Handle -or $s.Bound) { continue }
                if ($s.Handle.IsCompleted)
                {
                    $rows = @()
                    try { $rows = @($s.Ps.EndInvoke($s.Handle)) } catch { }
                    try { $s.Ps.Dispose(); $s.Rs.Close() } catch { }
                    $s.Ps = $null; $s.Rs = $null; $s.Handle = $null
                    $s.Bound = $true
                    # Scan and binding are timed separately on purpose. The scan runs in its
                    # own runspace, the binding CANNOT - WPF only touches its controls from
                    # the UI thread - so a long binding freezes every other tab's display
                    # even though their scans finished long ago. Two numbers, two causes.
                    $ended = [datetime]::Now
                    $scanSecs = if ($s.Started) { ($ended - $s.Started).TotalSeconds } else { 0 }
                    $bindStart = [datetime]::Now
                    & $bind_scan $key $rows
                    $bindSecs = ([datetime]::Now - $bindStart).TotalSeconds
                    # Formatted outside the try - see the note in $start_one_scan.
                    $line = "scan '{0}' ended {1:HH:mm:ss.fff}  scan {2:N1} s  bind {3:N1} s  {4} row(s)" -f $key, $ended, $scanSecs, $bindSecs, $rows.Count
                    Write-JfLine 'info' $line
                    # -SequentialScans: the queue moves on only now, so the next scan really
                    # does have the server to itself. Started AFTER the binding, because the
                    # binding holds the UI thread and would otherwise overlap the next scan.
                    if ($script:scan_queue -and $script:scan_queue.Count -gt 0)
                    {
                        & $start_one_scan $script:scan_queue.Dequeue()
                    }
                }
                else
                {
                    $running = $true
                    # Once a scan is past its paging loop it reports a named phase; without
                    # that the percentage would sit at 100 % while work visibly continues.
                    if ($s.State.Phase)
                    {
                        foreach ($e in & $scan_tabs $key) { $e.Tab.Header = '{0} ({1}…)' -f $Lang[$e.LabelKey], $s.State.Phase }
                    }
                    elseif ($s.State.Total -gt 0)
                    {
                        $pct = $Lang.LoadingPercent -f [int](100 * $s.State.Done / $s.State.Total)
                        foreach ($e in & $scan_tabs $key) { $e.Tab.Header = '{0} ({1})' -f $Lang[$e.LabelKey], $pct }
                    }
                }
            }
            # A queue still holding indexes means work is pending even though nothing is
            # running at this instant - without this the timer would stop between two
            # sequential scans and the rest would never start.
            if ($script:scan_queue -and $script:scan_queue.Count -gt 0) { $running = $true }
            # Report the end explicitly. Without this the status line keeps saying
            # "Refreshing tab…" forever, which reads like a run that never finished.
            if (-not $running)
            {
                $scan_timer.Stop()
                Set-Status 'StRefreshDone' (Get-Date -Format 'HH:mm:ss')
            }
        })
        & $start_scans $script:auto_scans

        # Best-effort cleanup if the window is closed while scans are still running.
        $window.Add_Closing({
            try { if ($scan_timer) { $scan_timer.Stop() } } catch { }
            foreach ($s in $script:scans)
            {
                try { if ($s.Ps -and $s.Handle -and -not $s.Handle.IsCompleted) { $s.Ps.Stop() } } catch { }
                try { if ($s.Ps) { $s.Ps.Dispose(); $s.Rs.Close() } } catch { }
            }
        })

        # ---- Library-scan warning banner ----
        # While Jellyfin runs a library scan the item counts can be incomplete (Video/
        # Episode items are briefly de-indexed), which is confusing. Poll the scheduled
        # task in the background (its own runspace, so the slow-ish call never blocks the
        # UI) and show a warning while the "RefreshLibrary" task is not Idle.
        $scan_watch_state = [hashtable]::Synchronized(@{ Running = $false; Percent = -1 })
        $watchScript = {
            param($ServerUrl, $ApiKey, $State)
            $headers = @{ 'Authorization' = "MediaBrowser Token=`"$ApiKey`"" }
            while ($true)
            {
                try {
                    $tasks = Invoke-RestMethod -Uri "$ServerUrl/ScheduledTasks" -Headers $headers -ErrorAction Stop
                    $scan  = $tasks | Where-Object { $_.Key -eq 'RefreshLibrary' } | Select-Object -First 1
                    $State.Running = [bool]($scan -and $scan.State -ne 'Idle')
                    # CurrentProgressPercentage is a double while running, null otherwise.
                    $State.Percent = if ($scan -and $null -ne $scan.CurrentProgressPercentage) { [int]$scan.CurrentProgressPercentage } else { -1 }
                } catch { }
                Start-Sleep -Seconds 5
            }
        }
        $watchRs = [runspacefactory]::CreateRunspace(); $watchRs.ApartmentState = 'MTA'; $watchRs.Open()
        $watchPs = [powershell]::Create(); $watchPs.Runspace = $watchRs
        $null = $watchPs.AddScript($watchScript).AddArgument($ServerUrl).AddArgument($ApiKey).AddArgument($scan_watch_state)
        $null = $watchPs.BeginInvoke()
        $warn_timer = [System.Windows.Threading.DispatcherTimer]::new()
        $warn_timer.Interval = [TimeSpan]::FromMilliseconds(1000)
        $warn_timer.Add_Tick({
            if ($scan_watch_state.Running)
            {
                $pct = [int]$scan_watch_state.Percent
                $warn_scan.Text = if ($pct -ge 0) { $Lang.WarnScanPercent -f $pct } else { $Lang.WarnScan }
                $warn_scan.Visibility = 'Visible'
            }
            else { $warn_scan.Visibility = 'Collapsed' }
        })
        $warn_timer.Start()
        $window.Add_Closing({
            try { if ($warn_timer) { $warn_timer.Stop() } } catch { }
            try { $watchPs.Stop() } catch { }
            try { $watchPs.Dispose(); $watchRs.Close() } catch { }
        })

        $null = $window.ShowDialog()
    }

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'
    $rs.ThreadOptions  = 'ReuseThread'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    $null = $ps.AddScript($sta.ToString()).AddArgument($Title).
        AddArgument($ServerUrl).AddArgument($ApiKey).AddArgument($UserId).AddArgument($ServerId).AddArgument($PathMappings).AddArgument($EverythingPath).AddArgument($StatePath).AddArgument($IconPath).AddArgument($OkListPath).AddArgument([bool]$IncludeSpecials).AddArgument($Lang).AddArgument($LangEn).AddArgument($MediaFolders).AddArgument([bool]$SequentialScans)
    # A terminating error inside the STA runspace - an unreadable companion file is the one
    # we raise on purpose - arrives here wrapped in a MethodInvocationException. Unwrapped it
    # reads like the message it is, and the exit code says something went wrong; without this
    # the tool ended with a stack trace and exit code 0.
    try { $null = $ps.Invoke() }
    catch
    {
        $msg = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
        try { $ps.Dispose(); $rs.Close() } catch { }
        Write-Host ''
        Write-Host $msg -ForegroundColor Red
        exit 1
    }
    $ps.Dispose()
    $rs.Close()
}

# ----------------------------------------------------------------------
# UI language. English (lang/en.json) is the base and the fallback; on top of it
# goes the file for the system's UI language, if one exists - so a language file
# only has to carry the keys it actually translates. -Language overrides the
# system setting.
# ----------------------------------------------------------------------
function Get-UiLanguage([string]$Dir, [string]$Culture)
{
    $lang = @{}
    $en = Join-Path $Dir 'en.json'
    if (Test-Path -LiteralPath $en -PathType Leaf)
    {
        try { $lang = Get-Content -LiteralPath $en -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable }
        catch { Write-Warning "lang/en.json unreadable: $($_.Exception.Message)" }
    }
    if (-not $Culture) { $Culture = [System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName }
    $f = Join-Path $Dir "$Culture.json"
    if ($Culture -ne 'en' -and (Test-Path -LiteralPath $f -PathType Leaf))
    {
        try
        {
            $lok = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
            foreach ($k in $lok.Keys) { $lang[$k] = $lok[$k] }
        }
        catch { Write-Warning "lang/$Culture.json unreadable: $($_.Exception.Message)" }
    }
    $lang.Remove('_comment')
    $lang
}

# ----------------------------------------------------------------------
# Load config (dot-source GetConfig from the config PS1, same pattern as the
# sibling Jellyfin projects). Explicit -ServerUrl/-ApiKey override the config.
# ----------------------------------------------------------------------
# This script moved into powershell\ when the C# rewrite took over the root. Its OWN files
# came with it - the config and the types - and are still found next to it. The shared ones
# did not, and must not: lang\, logo\ and the two state files are read and written by BOTH
# tools, so a decision made in one has to be the decision in the other.
$RootDir = Split-Path $PSScriptRoot -Parent

if ([string]::IsNullOrWhiteSpace($ConfigPath))
{
    $ConfigPath = Join-Path $PSScriptRoot 'jf-lint-config.ps1'
}

if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf))
{
    Write-Error "Config not found: $ConfigPath. Copy jf-lint-config.template.ps1 and fill in your values."
    exit 1
}

. $ConfigPath
$config = GetConfig

if (-not [string]::IsNullOrWhiteSpace($ServerUrl)) { $config.ServerUrl = $ServerUrl }
if (-not [string]::IsNullOrWhiteSpace($ApiKey))    { $config.ApiKey    = $ApiKey }

# ----------------------------------------------------------------------
# Does the config still match what this script expects? A config file on disk can be
# OLDER than the script - a setting added later simply is not in a file written months
# ago, and reading an absent property is an error under StrictMode. Checked here, at
# startup, so it is one clear message instead of a crash halfway through a scan.
#
# Deliberately NOT a version number in the config: that only works if it is remembered
# on every change, and nothing enforces that. The list below sits next to the code that
# uses these settings, so it cannot drift. (A version WOULD be the right tool if the
# MEANING of a setting ever changed rather than its presence - that has not happened.)
#
# The two cases are not equally bad, so they are not treated alike: without a server or
# a key nothing works at all, while a missing MediaFolders costs exactly one tab.
# ----------------------------------------------------------------------
$requiredSettings = 'ServerUrl', 'ApiKey'
$optionalSettings = [ordered]@{
    UserName       = 'an administrator is picked automatically'
    UserId         = 'an administrator is picked automatically'
    EverythingPath = 'the Everything search buttons stay hidden'
    Language       = "the system's UI language is used"
    MediaFolders   = 'the "unassigned folders" tab will not scan'
}
$configHas = $config.PSObject.Properties.Name

$missingRequired = @($requiredSettings | Where-Object { $_ -notin $configHas -or [string]::IsNullOrWhiteSpace($config.$_) })
if ($missingRequired.Count -gt 0)
{
    Write-Error "Config incomplete: $($missingRequired -join ', ') missing or empty in $ConfigPath. Compare it against jf-lint-config.template.ps1."
    exit 1
}

# Anything optional that is absent is added as $null, so the rest of the script can read
# every setting plainly instead of guarding each one.
foreach ($setting in $optionalSettings.Keys)
{
    if ($setting -in $configHas) { continue }
    Write-Host "  Note:     '$setting' is not in the config - $($optionalSettings[$setting])." -ForegroundColor DarkYellow
    $config | Add-Member -NotePropertyName $setting -NotePropertyValue $null
}

$ServerUrl = $config.ServerUrl.TrimEnd('/')
$ApiKey    = $config.ApiKey

$headers = @{
    'Authorization' = "MediaBrowser Token=`"$ApiKey`""
    'Content-Type'  = 'application/json'
}

# ----------------------------------------------------------------------
# Connection test
# ----------------------------------------------------------------------
try
{
    $systemInfo = Invoke-RestMethod -Uri "$ServerUrl/System/Info" -Headers $headers -Method Get -ErrorAction Stop
    Write-Host "Connected to Jellyfin '$($systemInfo.ServerName)' v$($systemInfo.Version)" -ForegroundColor Green
}
catch
{
    Write-Error "Connection to Jellyfin failed: $_"
    exit 1
}

# ----------------------------------------------------------------------
# Resolve a user for the query. /Items without a user context can return an
# inconsistent set that silently omits items, so the listing is user-scoped.
# Order: config UserId, config UserName (looked up), else first administrator.
# ----------------------------------------------------------------------
# No Get-Prop guards below: the startup check above guarantees every optional setting
# exists, so these read plainly. Get-Prop stays for JELLYFIN's data, which is where it
# is actually needed - the server omits fields and no check here can change that.
$jellyfinUserId = $null
if (-not [string]::IsNullOrWhiteSpace($config.UserId))
{
    $jellyfinUserId = $config.UserId
    Write-Host '  User:     from config UserId' -ForegroundColor DarkGray
}
else
{
    try
    {
        $users = Invoke-RestMethod -Uri "$ServerUrl/Users" -Headers $headers -Method Get -ErrorAction Stop
        if (-not [string]::IsNullOrWhiteSpace($config.UserName))
        {
            $match = $users | Where-Object { $_.Name -eq $config.UserName } | Select-Object -First 1
            if ($match) { $jellyfinUserId = $match.Id }
            else { Write-Warning "Config UserName '$($config.UserName)' not found on the server." }
        }
        if (-not $jellyfinUserId)
        {
            $admin  = $users | Where-Object { $_.Policy.IsAdministrator } | Select-Object -First 1
            $picked = if ($admin) { $admin } else { $users | Select-Object -First 1 }
            if ($picked) { $jellyfinUserId = $picked.Id }
        }
        $chosen = $users | Where-Object { $_.Id -eq $jellyfinUserId } | Select-Object -First 1
        if ($chosen) { Write-Host "  User:     $($chosen.Name)" -ForegroundColor DarkGray }
    }
    catch
    {
        Write-Warning "Could not list Jellyfin users ($_). Falling back to a user-less query, which may omit some items."
    }
}

# ----------------------------------------------------------------------
# Query the virtual "missing" episode items. IsMissing=true returns episodes the
# provider lists and that have already aired but for which you have no file -
# exactly what Jellyfin greys out. (Future/unaired episodes are IsUnaired and are
# not included; you can't have them yet anyway.)
#
# Read in pages so a progress bar can show how far the read has got: the first
# response carries TotalRecordCount, and each page advances StartIndex.
# ----------------------------------------------------------------------
# Formats a "<missing> / <total>" suffix, or just "<missing>" when the total is
# unknown (series whose totals lookup failed, or GridView where it is skipped).
function Format-MissingCount([int]$missing, $total)
{
    if ($null -ne $total -and [int]$total -gt 0) { "$missing / $([int]$total)" } else { "$missing" }
}

# Reads the missing episodes (paged), filters to aired non-specials, computes the
# per-series/season counts and (except GridView) the "<missing> / <total>" totals,
# and builds one flat row per episode. Returned as a single object so the WPF view
# can call it again on refresh without restarting the whole script.
function Get-MissingData
{
    $base = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Episode&IsMissing=true" +
            '&Fields=PremiereDate,SeriesId,SeasonId&SortBy=SeriesSortName,ParentIndexNumber,IndexNumber&SortOrder=Ascending'
    if ($jellyfinUserId) { $base += "&userId=$jellyfinUserId" }

    $pageSize = 500
    $startIndex = 0
    $total = $null
    $items = [System.Collections.Generic.List[object]]::new()

    do
    {
        try
        {
            $response = Invoke-RestMethod -Uri "$base&StartIndex=$startIndex&Limit=$pageSize" -Headers $headers -Method Get -ErrorAction Stop
        }
        catch
        {
            Write-Progress -Activity 'Reading missing episodes' -Completed
            Write-Error "Missing-episode query failed: $_"
            exit 1
        }

        if ($null -eq $total) { $total = [int]$response.TotalRecordCount }
        foreach ($it in @($response.Items)) { $items.Add($it) }
        $startIndex = $items.Count

        $pct = if ($total -gt 0) { [int](100 * $items.Count / $total) } else { 100 }
        Write-Progress -Activity 'Reading missing episodes' -Status "$($items.Count) / $total" -PercentComplete $pct
    }
    while ($items.Count -lt $total -and @($response.Items).Count -gt 0)

    Write-Progress -Activity 'Reading missing episodes' -Completed

    $items = @($items)

    # Exclude specials (season 0) unless asked for. ParentIndexNumber is the season.
    if (-not $IncludeSpecials)
    {
        $items = @($items | Where-Object { $_.ParentIndexNumber -ne 0 })
    }

    # Keep only episodes that have actually aired: a real air date, today or earlier.
    # Despite IsMissing=true, Jellyfin still returns some future-dated episodes and
    # some with no date at all (TBA). You cannot obtain those yet, so they are dropped
    # (same spirit as excluding specials: list only episodes you could have but don't).
    $today = (Get-Date).Date
    $items = @($items | Where-Object {
        (Get-Prop $_ 'PremiereDate') -and ([datetime]$_.PremiereDate).Date -le $today
    })

    $missBySeries  = @{}
    $missByKey     = @{}
    $totalBySeries = @{}
    $totalByKey    = @{}   # intentionally empty: per-season totals are too slow here
    $rows          = $null
    $title         = "Missing episodes ($($items.Count))"

    if ($items.Count -gt 0)
    {
        # Persistent status line (unlike the progress bars, which clear when done) so
        # the work after the read never looks like a silent hang.
        Write-Host "  Missing episodes (aired): $($items.Count)" -ForegroundColor DarkGray

        # Missing counts per series / per season (keyed by series name, matching how
        # the output groups). Group headers show "<missing> / <total>".
        foreach ($it in $items)
        {
            $n = $it.SeriesName
            $k = "$n|$([int]$it.ParentIndexNumber)"
            $missBySeries[$n] = [int]$missBySeries[$n] + 1
            $missByKey[$k]    = [int]$missByKey[$k] + 1
        }

        # Total episode count per series (present + missing), so series headers can
        # show "<missing> / <total>". Present episodes per series come from ONE bulk
        # query over the Series items (RecursiveItemCount); total = present + missing.
        # Per-SEASON totals are deliberately NOT fetched (no cheap bulk source here);
        # season headers show the missing count alone. Skipped for -OutView GridView.
        if ($OutView -ne 'GridView')
        {
            Write-Host '  Reading series totals...' -ForegroundColor DarkGray
            $seriesUrl = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Series&Fields=RecursiveItemCount&EnableImages=false"
            if ($jellyfinUserId) { $seriesUrl += "&userId=$jellyfinUserId" }
            try
            {
                $seriesItems = @((Invoke-RestMethod -Uri $seriesUrl -Headers $headers -Method Get -TimeoutSec 60 -ErrorAction Stop).Items)
                $presentBySeries = @{}
                foreach ($s in $seriesItems) { $presentBySeries[$s.Name] = [int]$presentBySeries[$s.Name] + [int]$s.RecursiveItemCount }
                foreach ($n in $missBySeries.Keys) { $totalBySeries[$n] = [int]$presentBySeries[$n] + [int]$missBySeries[$n] }
            }
            catch
            {
                # totals unavailable -> series headers fall back to the missing count
            }
        }

        # GridView / WPF both work off one flat row per missing episode. (Console
        # uses $items directly, so the rows are built only when needed.)
        if ($OutView -ne 'Console')
        {
            $rows = @($items | ForEach-Object {
                $seasonNo = if ($null -ne $_.ParentIndexNumber) { [int]$_.ParentIndexNumber } else { 0 }
                $epNo     = if ($null -ne $_.IndexNumber) { [int]$_.IndexNumber } else { $null }
                $epLabel  = if ($null -ne $epNo) { '{0:D2}' -f $epNo } else { '??' }
                $sName    = $_.SeriesName
                # Group headers carry the counts: the WPF view groups by these label
                # strings, so "<name>  <missing> / <total> missing" shows in the header.
                $seriesLabel = '{0}   {1} missing' -f $sName, (Format-MissingCount $missBySeries[$sName] $totalBySeries[$sName])
                $seasonLabel = 'Season {0}   {1} missing' -f $seasonNo, (Format-MissingCount $missByKey["$sName|$seasonNo"] $totalByKey["$sName|$seasonNo"])
                [pscustomobject]@{
                    Series      = $sName
                    SeriesId    = $_.SeriesId
                    SeasonId    = $_.SeasonId
                    Season      = $seasonNo
                    Episode     = $epNo
                    Code        = 'S{0:D2}E{1}' -f $seasonNo, $epLabel
                    Title       = $_.Name
                    # ToLocalTime: the stored value is midnight LOCAL of the air date, so the
                    # UTC day it parses to is one too early. See the filter above.
                    Aired       = if ($_.PremiereDate) { ([datetime]$_.PremiereDate).ToLocalTime().ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture) } else { '' }
                    SeriesLabel = $seriesLabel
                    SeasonLabel = $seasonLabel
                    # Series-level numbers the WPF sort bar orders the series groups by.
                    # Same on every row of a series, so a primary sort on them keeps each
                    # series contiguous (the tree stays intact) and only reorders series.
                    SeriesMissing = [int]$missBySeries[$sName]
                    SeriesTotal   = if ($null -ne $totalBySeries[$sName]) { [int]$totalBySeries[$sName] } else { [int]$missBySeries[$sName] }
                }
            })
        }
    }

    [pscustomobject]@{
        Items         = $items
        Rows          = $rows
        Title         = $title
        TotalBySeries = $totalBySeries
        TotalByKey    = $totalByKey
    }
}

# WPF loads every tab - including the missing episodes - in its own background runspace
# and shows its progress in the tab headers, so the window opens at once and there is
# nothing to query out here. Handled before Get-MissingData for exactly that reason.
if ($OutView -eq 'WPF')
{
    # Build the Jellyfin->Windows folder mappings only here: they are only used to
    # open an episode's folder on double-click, they need SMB reachability, and the
    # scan would be wasted cost (and could hang if the NAS is offline) in other modes.
    $pathMappings = @()
    if (Get-Command GetPathMappings -ErrorAction SilentlyContinue)
    {
        try { $pathMappings = @(GetPathMappings) }
        catch { Write-Warning "Path mappings unavailable, double-click to open folder disabled: $_" }
    }
    # First existing icon candidate becomes the window icon (.ico preferred).
    # Precedence: -Language beats the config, the config beats the system UI language.
    $langWish = if ($Language) { $Language } else { $config.Language }
    $uiLang   = Get-UiLanguage (Join-Path $RootDir 'lang') $langWish
    # The English base separately: the console mirror of every status message uses it.
    $uiLangEn = Get-UiLanguage (Join-Path $RootDir 'lang') 'en'
    $iconPath = @('logo\jellyfin.ico', 'logo\jellyfin.png', 'jellyfin.ico', 'jellyfin.png') |
        ForEach-Object { Join-Path $RootDir $_ } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        Select-Object -First 1

    Write-Host '  Opening window...' -ForegroundColor DarkGray
    Show-MissingWpf -Title "Jellyfin Lint v$($script:Version)" -ServerUrl $ServerUrl -ApiKey $ApiKey `
        -UserId $jellyfinUserId -ServerId $systemInfo.Id -PathMappings $pathMappings `
        -MediaFolders $config.MediaFolders `
        -EverythingPath $config.EverythingPath `
        -StatePath (Join-Path $RootDir 'Jellyfin-Lint-WpfState.json') `
        -OkListPath (Join-Path $RootDir 'Jellyfin-Lint-MismatchOk.json') `
        -IconPath $iconPath -Lang $uiLang -LangEn $uiLangEn -IncludeSpecials:$IncludeSpecials `
        -SequentialScans:$SequentialScans
    exit 0
}

$data          = Get-MissingData
$items         = $data.Items

if ($items.Count -eq 0)
{
    Write-Host ''
    Write-Host 'No missing episodes found.' -ForegroundColor Green
    Write-Host '(If you expected some: check that "Display missing episodes within seasons" is enabled on the TV library and that a metadata refresh has run.)' -ForegroundColor DarkGray
    exit 0
}

$totalBySeries = $data.TotalBySeries
$totalByKey    = $data.TotalByKey
$rows          = $data.Rows
$title         = $data.Title

if ($OutView -eq 'GridView')
{
    Write-Host '  Opening grid...' -ForegroundColor DarkGray
    $rows | Sort-Object Series, Season, Episode |
        Select-Object Series, Season, Episode, Code, Title, Aired |
        Out-GridView -Title $title
    exit 0
}

# ----------------------------------------------------------------------
# Console (default): print grouped by series, then season. Sorting is done
# client-side so the output is stable regardless of what the server returns.
# ----------------------------------------------------------------------
Write-Host ''
Write-Host "Missing episodes: $($items.Count)" -ForegroundColor Yellow
Write-Host ''

$bySeries = $items | Group-Object -Property SeriesName | Sort-Object Name
foreach ($series in $bySeries)
{
    $seriesCount = Format-MissingCount $series.Group.Count $totalBySeries[$series.Name]
    Write-Host ("{0}   {1} missing" -f $series.Name, $seriesCount) -ForegroundColor Cyan

    $bySeason = $series.Group | Group-Object -Property ParentIndexNumber |
        Sort-Object { [int]$_.Name }
    foreach ($season in $bySeason)
    {
        $seasonNo = if ($null -ne $season.Name -and $season.Name -ne '') { [int]$season.Name } else { 0 }
        $seasonLabel = if ($seasonNo -eq 0) { 'Specials' } else { "Season $seasonNo" }
        $seasonCount = Format-MissingCount $season.Group.Count $totalByKey["$($series.Name)|$seasonNo"]
        Write-Host ("  {0}   {1} missing" -f $seasonLabel, $seasonCount) -ForegroundColor DarkCyan

        foreach ($ep in ($season.Group | Sort-Object { [int]$_.IndexNumber }))
        {
            $epIndex = Get-Prop $ep 'IndexNumber'
            $epNo = if ($null -ne $epIndex) { '{0:D2}' -f [int]$epIndex } else { '??' }
            $code = 'S{0:D2}E{1}' -f $seasonNo, $epNo
            $epAired = Get-Prop $ep 'PremiereDate'
            $aired = if ($epAired) { ([datetime]$epAired).ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture) } else { '' }
            $line  = "    {0}  {1}" -f $code, (Get-Prop $ep 'Name')
            if ($aired) { $line += "  ($aired)" }
            Write-Host $line
        }
    }
    Write-Host ''
}
