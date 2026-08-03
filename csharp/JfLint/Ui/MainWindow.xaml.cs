#nullable enable

using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using JfLint.Scans;

namespace JfLint.Ui;

/// <summary>
/// The window. Builds itself from <see cref="TabRegistry"/> and <see cref="Toolbar"/>, and
/// fills itself from <see cref="ScanRegistry"/>.
/// </summary>
/// <remarks>
/// Nothing in here knows the name of a tab, the order of the tabs or the name of a button.
/// Everything walks a table, which is the whole reason the tables exist.
/// </remarks>
public partial class MainWindow : Window
{
    private const double MinZoom = 0.5;
    private const double MaxZoom = 3.0;

    private readonly Session _session;
    private readonly Dictionary<string, TabPage> _pages = new(StringComparer.Ordinal);
    private readonly Dictionary<string, Button> _buttons = new(StringComparer.Ordinal);
    private readonly Dictionary<string, ScanState> _running = new(StringComparer.OrdinalIgnoreCase);
    private readonly ObservableCollection<LogEntry> _appLog = [];
    private readonly DispatcherTimer _tick = new() { Interval = TimeSpan.FromMilliseconds(200) };
    private readonly WindowSettings _state = WindowSettings.Load();
    private readonly ScaleTransform _zoom;
    private PathMap _paths = PathMap.Empty;
    private TextBlock? _appLogHeader;
    private TabItem? _appLogTab;
    private string _serverId = string.Empty;
    private bool _canRemove;

    /// <summary>
    /// Initializes a new instance of the <see cref="MainWindow"/> class.
    /// </summary>
    /// <param name="session">The connection, settings and texts.</param>
    public MainWindow(Session session)
    {
        _session = session;
        InitializeComponent();

        TabRegistry.Verify();
        Title = "jf-lint  -  " + session.Config.ServerUrl;
        _zoom = (ScaleTransform)FindName("Zoom");

        BuildToolbar();
        foreach (var tab in TabRegistry.All)
        {
            _pages[tab.Key] = BuildTab(tab);
        }

        // ONE implicit style catches every tooltip there is - cells, buttons, anything added
        // later - and it hands them the window's own transform rather than a copy. A tooltip
        // lives in its own popup window, so it is not a visual child of the zoomed content
        // and stays at 100 % otherwise. Measured: 282x26 px at 100 % and at 140 % alike.
        var tipStyle = new Style(typeof(ToolTip));
        tipStyle.Setters.Add(new Setter(LayoutTransformProperty, _zoom));
        Resources.Add(typeof(ToolTip), tipStyle);

        // Everything already written before the window existed, then every line after it.
        // Subscribing without the snapshot would lose the config and connection lines, which
        // are the ones worth seeing when something went wrong at startup.
        foreach (var entry in Log.Snapshot()) { _appLog.Add(entry); }
        Log.Written += OnLogWritten;

        _tick.Tick += (_, _) => UpdateStatus();
        Tabs_Main.SelectionChanged += (_, _) => UpdateButtons();
        PreviewKeyDown += OnPreviewKeyDown;
        PreviewMouseWheel += OnPreviewMouseWheel;
        Loaded += OnLoaded;
        Closing += (_, _) => SaveState();
        Closed += (_, _) => Log.Written -= OnLogWritten;

        RestoreState();
        UpdateButtons();
    }

    /// <summary>
    /// Raised on the UI thread once no check is still running.
    /// </summary>
    /// <remarks>
    /// For the offscreen render, which has to wait for the rows before there is anything
    /// worth looking at. Nothing else subscribes.
    /// </remarks>
    public event Action? AllScansFinished;

    /// <summary>Gets the tab keys, in display order.</summary>
    public static IReadOnlyList<string> TabKeys => TabRegistry.All.Select(t => t.Key).ToList();

    /// <summary>Brings one tab to the front.</summary>
    /// <param name="key">Its key.</param>
    public void SelectTab(string key)
    {
        var index = TabRegistry.All.ToList().FindIndex(t => string.Equals(t.Key, key, StringComparison.Ordinal));
        if (index >= 0)
        {
            Tabs_Main.SelectedIndex = index;
        }
    }

    /// <summary>
    /// Renders the removal confirmation to a PNG, without removing anything.
    /// </summary>
    /// <param name="path">Where to write it.</param>
    /// <returns>True when there was a removable row to build it from.</returns>
    /// <remarks>
    /// The dialog is the only thing standing between a click and entries leaving the
    /// database, so it has to be looked at - and looking at it must not cost a deletion.
    /// It is shown far off the desktop, rendered and closed; nothing is ever confirmed.
    /// </remarks>
    public bool PreviewRemovalDialog(string path)
    {
        foreach (var tab in TabRegistry.All)
        {
            var page = _pages[tab.Key];
            var victims = Removal.Collect(page.AllRows);
            if (victims.Count == 0)
            {
                continue;
            }

            var blocked = Removal.BackOnDisk(victims);
            var dialog = Removal.BuildConfirm(this, Lang, victims, blocked, _zoom);
            dialog.Owner = null;
            dialog.WindowStartupLocation = WindowStartupLocation.Manual;
            dialog.Left = -10000;
            dialog.Top = -10000;
            dialog.Show();
            Screenshot.Save(dialog, path);
            dialog.Close();
            Log.Info(string.Create(
                CultureInfo.InvariantCulture,
                $"removal dialog rendered from '{tab.Key}': {victims.Count} entry/entries, {blocked.Count} back on disk"));
            return true;
        }

        return false;
    }

    private Lang Lang => _session.Lang;

    // ---- start up and shut down ------------------------------------------------------

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        _tick.Start();

        // Both touch the network, so they happen off the UI thread even though neither takes
        // long. A window that is frozen before it has drawn once looks broken, however
        // briefly, and the path mappings run `net view` against the NAS.
        Task.Run(() => _session.User.GetPathMappings())
            .ContinueWith(
                t => _paths = t.IsCompletedSuccessfully ? new PathMap(t.Result) : PathMap.Empty,
                TaskScheduler.Default);
        Task.Run(() => _session.Client.GetJson<SystemInfo>("/System/Info").Id ?? string.Empty)
            .ContinueWith(t => _serverId = t.IsCompletedSuccessfully ? t.Result : string.Empty, TaskScheduler.Default);

        // Asked once. Without the plugin the removal button stays off for good - see
        // Removal for why there is no fallback to Jellyfin's own delete route.
        Task.Run(() => Removal.PluginAvailable(_session.Client))
            .ContinueWith(
                t => Dispatcher.InvokeAsync(() =>
                {
                    _canRemove = t.IsCompletedSuccessfully && t.Result;
                    if (!_canRemove) { Log.Warn(Lang.T("RemoveNoPlugin")); }
                    UpdateButtons();
                }),
                TaskScheduler.Default);

        RefreshAll();
    }

    private void RefreshAll()
    {
        foreach (var scanKey in TabRegistry.All
                     .Where(t => t.ScanKey is not null)
                     .Select(t => t.ScanKey!)
                     .Distinct(StringComparer.OrdinalIgnoreCase))
        {
            StartScan(scanKey);
        }
    }

    /// <summary>
    /// Starts one check and fills its tabs when it finishes.
    /// </summary>
    /// <param name="scanKey">Which check.</param>
    /// <remarks>
    /// The scans run at the same time and each tab fills the moment its own is done, rather
    /// than all of them at the end: the log takes half a second and the disk ones take
    /// several, and waiting for the slowest to show the fastest is a window that looks empty
    /// for no reason.
    /// </remarks>
    private void StartScan(string scanKey)
    {
        if (_running.ContainsKey(scanKey))
        {
            return;   // already on its way; starting it twice would just double the traffic
        }

        var state = new ScanState();
        _running[scanKey] = state;
        _tick.Start();

        foreach (var tab in TabRegistry.For(scanKey))
        {
            _pages[tab.Key].ShowMessage(Lang.T("StLoading"));
        }

        Task.Run(() => _session.Run(scanKey, state))
            .ContinueWith(
                task => Dispatcher.InvokeAsync(() => FinishScan(scanKey, task)),
                TaskScheduler.Default);
    }

    private void FinishScan(string scanKey, Task<IReadOnlyList<IScanRow>> task)
    {
        _running.Remove(scanKey);

        if (!task.IsCompletedSuccessfully)
        {
            var reason = task.Exception?.GetBaseException().Message ?? "unknown";
            Log.Err("scan '" + scanKey + "' failed: " + reason);
            foreach (var tab in TabRegistry.For(scanKey))
            {
                _pages[tab.Key].ShowMessage(reason);
            }

            return;
        }

        var rows = task.Result;
        var tabs = TabRegistry.For(scanKey).ToList();
        foreach (var tab in tabs)
        {
            // A scan that fills one tab does not tag its rows; one that fills several does.
            // Filtering on the key when there is only one tab would drop everything - and
            // only findings rows carry a key at all, which is why the cast is here.
            var mine = tabs.Count == 1
                ? rows
                : rows.Where(r => r is Row row && string.Equals(row.TabKey, tab.Key, StringComparison.Ordinal)).ToList();
            _pages[tab.Key].Bind(mine);
        }

        UpdateStatus();
        UpdateButtons();
        if (_running.Count == 0)
        {
            AllScansFinished?.Invoke();
        }
    }

    // ---- building ---------------------------------------------------------------------

    private void BuildToolbar()
    {
        foreach (var button in Toolbar.Buttons)
        {
            if (button is null)
            {
                Toolbar_Main.Items.Add(new Separator());
                continue;
            }

            var glyph = new TextBlock
            {
                Text = button.Glyph,
                FontFamily = new FontFamily("Segoe MDL2 Assets"),
                FontSize = 14,
                Margin = new Thickness(0, 0, 6, 0),

                // A horizontal StackPanel STRETCHES its children, and a stretched TextBlock
                // draws at the top of the space it is given - so the glyph sat 2 px above the
                // label while every box measurement reported them both centred. Only a scaled
                // render and counting ink rows showed it.
                VerticalAlignment = VerticalAlignment.Center
            };

            var content = new StackPanel { Orientation = Orientation.Horizontal };
            content.Children.Add(glyph);
            content.Children.Add(new TextBlock
            {
                Text = Lang.T(button.LabelKey),
                VerticalAlignment = VerticalAlignment.Center
            });

            var control = new Button
            {
                Content = content,
                ToolTip = Lang.T(button.TipKey),
                Padding = new Thickness(8, 4, 8, 4),
                Tag = button
            };
            control.Click += OnToolbarClick;

            _buttons[button.Key] = control;
            Toolbar_Main.Items.Add(control);
        }

        Toolbar_Main.Items.Add(new Separator());
        Toolbar_Main.Items.Add(new TextBlock
        {
            Name = "Zoom_Label",
            VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(4, 0, 4, 0)
        });
    }

    private TextBlock ZoomLabel => Toolbar_Main.Items.OfType<TextBlock>().Last();

    /// <summary>
    /// Builds one tab from its definition.
    /// </summary>
    /// <param name="tab">What it is.</param>
    /// <returns>The page, so rows can be handed to it later.</returns>
    private TabPage BuildTab(TabDefinition tab)
    {
        var grid = new DataGrid
        {
            Style = (Style)FindResource(tab.ScanKey is null ? "Grid_AppLog" : "Grid_Findings"),
            Name = "Grid_" + tab.Key
        };

        var message = new TextBlock
        {
            Margin = new Thickness(8),
            Foreground = Brushes.Gray,
            Visibility = Visibility.Collapsed
        };

        var hint = new TextBlock
        {
            Text = Lang.T(tab.HintKey),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(8, 6, 8, 2),
            Foreground = Brushes.DimGray
        };

        var filter = new TextBox { Padding = new Thickness(4), Margin = new Thickness(8, 2, 8, 6) };

        var layout = new DockPanel();
        DockPanel.SetDock(hint, Dock.Top);
        DockPanel.SetDock(filter, Dock.Top);
        DockPanel.SetDock(message, Dock.Top);
        layout.Children.Add(hint);
        layout.Children.Add(filter);
        layout.Children.Add(message);
        layout.Children.Add(grid);

        var item = new TabItem { Content = layout };
        Tabs_Main.Items.Add(item);

        TabPage page;
        if (tab.ScanKey is null)
        {
            BuildAppLogColumns(grid);
            grid.ItemsSource = _appLog;
            _appLogHeader = new TextBlock();
            _appLogTab = item;
            item.Header = _appLogHeader;
            page = new TabPage(tab, Lang.T(tab.HeaderKey), item, grid, message, filter, null);
            UpdateAppLogHeader();
        }
        else
        {
            foreach (var column in tab.Columns)
            {
                grid.Columns.Add(BuildColumn(column, tab.Monospace));
            }

            grid.MouseDoubleClick += OnRowDoubleClick;
            grid.SelectionChanged += (_, _) => UpdateButtons();
            grid.ContextMenu = BuildRowMenu();
            grid.PreviewMouseRightButtonDown += OnGridRightButtonDown;
            grid.PreviewKeyDown += OnGridPreviewKeyDown;
            item.Header = Lang.T(tab.HeaderKey);
            page = new TabPage(
                tab, Lang.T(tab.HeaderKey), item, grid, message, filter,
                (GroupStyle)FindResource("Group_Findings"));
        }

        filter.TextChanged += (_, _) => page.ApplyFilter();
        return page;
    }

    private DataGridTextColumn BuildColumn(ColumnSpec spec, bool monospace) => new()
    {
        Header = Lang.T(spec.HeaderKey),
        Binding = new Binding(spec.Binding),
        Width = spec.Width,
        MinWidth = 40,
        ElementStyle = (Style)FindResource(monospace ? "Text_Mono" : "Text_Ellipsis"),

        // The finding column is sorted by SortKey rather than by its own text: the text is
        // written for a reader, the key carries the order the scan meant.
        SortMemberPath = spec.Binding == nameof(Row.Finding) ? nameof(Row.SortKey) : spec.Binding
    };

    private void BuildAppLogColumns(DataGrid grid)
    {
        // Fixed pitch, like the server-log tab: these are log lines, and the timestamps only
        // line up between rows if every digit is the same width.
        var cell = (Style)FindResource("Text_Mono");
        grid.Columns.Add(new DataGridTextColumn
        {
            Header = Lang.T("ColWhen"), Binding = new Binding(nameof(LogEntry.When)),
            Width = 90, ElementStyle = cell
        });
        grid.Columns.Add(new DataGridTextColumn
        {
            Header = Lang.T("ColLogLevel"), Binding = new Binding(nameof(LogEntry.Level)),
            Width = 70, ElementStyle = cell
        });
        grid.Columns.Add(new DataGridTextColumn
        {
            Header = Lang.T("ColMessage"), Binding = new Binding(nameof(LogEntry.Text)),
            Width = 900, ElementStyle = cell
        });
    }

    // ---- the row menu -----------------------------------------------------------------

    /// <summary>
    /// The right-click menu for one grid, built from <see cref="RowMenu.Entries"/>.
    /// </summary>
    /// <returns>The menu, not yet attached.</returns>
    /// <remarks>
    /// <para>
    /// One menu per grid rather than one shared: a <see cref="ContextMenu"/> has a single
    /// parent, so sharing would move it from grid to grid as it opens.
    /// </para>
    /// <para>
    /// It gets the window's own <see cref="ScaleTransform"/>, the same instance, not a copy.
    /// A menu lives in its own popup window and is therefore not a visual child of the zoomed
    /// content - without this it stays at 100 % beside content scaled to 140 %. Tooltips are
    /// covered by an implicit style in the constructor; menus cannot be, which is why this
    /// line has to be here and not there.
    /// </para>
    /// </remarks>
    private ContextMenu BuildRowMenu()
    {
        var menu = new ContextMenu { LayoutTransform = _zoom };
        foreach (var entry in RowMenu.Entries)
        {
            if (entry is null)
            {
                menu.Items.Add(new Separator());
                continue;
            }

            var item = new MenuItem
            {
                Header = Lang.T(entry.LabelKey),
                InputGestureText = entry.GestureKey is null ? string.Empty : Lang.T(entry.GestureKey),
                Tag = entry
            };
            item.Click += OnRowMenuClick;
            menu.Items.Add(item);
        }

        menu.Opened += (sender, _) => UpdateRowMenu(sender as ContextMenu);
        return menu;
    }

    /// <summary>Greys out the entries that cannot do anything right now.</summary>
    /// <param name="menu">The menu being opened.</param>
    /// <remarks>
    /// Same conditions as the toolbar, and deliberately so: the two offer the same actions,
    /// and an entry that is live in one place and dead in the other is a bug report waiting
    /// to happen.
    /// </remarks>
    private void UpdateRowMenu(ContextMenu? menu)
    {
        if (menu is null)
        {
            return;
        }

        var rows = SelectedRows();
        foreach (var item in menu.Items.OfType<MenuItem>())
        {
            item.IsEnabled = (item.Tag as RowMenuEntry)?.Key switch
            {
                "CopyDiag" => rows.Any(RowFacts.IsActionable),
                "Remove" => _canRemove && Removal.Collect(rows).Count > 0,
                _ => true
            };
        }
    }

    private void OnRowMenuClick(object sender, RoutedEventArgs e)
    {
        switch ((sender as MenuItem)?.Tag as RowMenuEntry)
        {
            case { Key: "CopyDiag" }:
                CopyDiagnosis();
                break;

            case { Key: "Remove" }:
                RemoveSelected();
                break;
        }
    }

    /// <summary>
    /// Makes a right-click select the row under the cursor.
    /// </summary>
    /// <param name="sender">The grid.</param>
    /// <param name="e">The click.</param>
    /// <remarks>
    /// <para>
    /// A WPF DataGrid does not do this by itself. Without it, opening the menu on an
    /// unselected row leaves the selection where it was, so every entry acts on something
    /// else - which reads as a broken menu rather than as a missing selection. It matters
    /// most for the one entry that changes anything.
    /// </para>
    /// <para>
    /// An existing multi-row selection is left alone: right-clicking INSIDE it has to keep
    /// all of it, which is what one expects when removing several at once. The grid also
    /// takes focus, or it draws the row in the inactive-selection grey, which on this theme
    /// is almost invisible - the menu then acts on a row the user cannot see is chosen.
    /// </para>
    /// </remarks>
    private void OnGridRightButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (sender is not DataGrid grid || RowUnder(e) is not { } row)
        {
            return;
        }

        if (!grid.SelectedItems.Contains(row))
        {
            grid.SelectedItem = row;
        }

        grid.Focus();
    }

    /// <summary>Ctrl+D copies the diagnosis, the same as the menu entry.</summary>
    /// <param name="sender">The grid.</param>
    /// <param name="e">The key.</param>
    private void OnGridPreviewKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.D && Keyboard.Modifiers == ModifierKeys.Control)
        {
            CopyDiagnosis();
            e.Handled = true;
        }
    }

    /// <summary>
    /// Puts what the tool knows about the selected rows on the clipboard, and in the log.
    /// </summary>
    /// <remarks>
    /// It asks the server and reads the disk, so it runs off the UI thread - a folder on a
    /// share that has gone to sleep takes seconds, and a window that freezes for them reads
    /// as a hang. The log gets the text as well: the clipboard holds one thing at a time, and
    /// the answer is worth still having after the next copy.
    /// </remarks>
    private void CopyDiagnosis()
    {
        var rows = SelectedRows();
        if (!rows.Any(RowFacts.IsActionable))
        {
            Status_Text.Text = Lang.T("StSelectRow");
            return;
        }

        var context = new DiagnosisContext(
            _session.Client, _session.Config.ServerUrl, _serverId, ToWindowsPath);

        Cursor = Cursors.Wait;
        Task.Run(() => Diagnosis.Build(rows, context))
            .ContinueWith(
                task => Dispatcher.InvokeAsync(() =>
                {
                    Cursor = null;
                    if (!task.IsCompletedSuccessfully)
                    {
                        Log.Err("diagnosis failed: " + (task.Exception?.GetBaseException().Message ?? "unknown"));
                        return;
                    }

                    if (task.Result is not { } result)
                    {
                        Status_Text.Text = Lang.T("StNoDiagnosis");
                        return;
                    }

                    Log.Info("Diagnosis:" + Environment.NewLine + result.Text);

                    // The status says WHICH row, not the text that was copied - the text is
                    // several lines and would fill the status bar with the answer the user is
                    // about to read in the log or paste somewhere anyway.
                    CopyToClipboard(
                        result.Text,
                        result.Count == 1 ? "StDiagCopied" : "StDiagCopiedMany",
                        result.Count == 1 ? result.Label : result.Count.ToString(CultureInfo.InvariantCulture));
                }),
                TaskScheduler.Default);
    }

    /// <summary>The row under a mouse event, or null for a header or empty space.</summary>
    /// <param name="e">The event.</param>
    /// <returns>The row object, or null.</returns>
    private static object? RowUnder(MouseButtonEventArgs e)
    {
        for (var d = e.OriginalSource as DependencyObject; d is not null; d = VisualTreeHelper.GetParent(d))
        {
            if (d is DataGridRow row)
            {
                return row.Item;
            }
        }

        return null;
    }

    // ---- the toolbar ------------------------------------------------------------------

    private TabPage? CurrentPage()
    {
        var index = Tabs_Main.SelectedIndex;
        return index >= 0 && index < TabRegistry.All.Count
            ? _pages[TabRegistry.All[index].Key]
            : null;
    }

    private object? CurrentRow() => CurrentPage()?.SelectedRow;

    private IReadOnlyList<object> SelectedRows() => CurrentPage()?.SelectedRows ?? [];

    /// <summary>
    /// Greys out what cannot be done right now.
    /// </summary>
    /// <remarks>
    /// Driven off the same table the buttons were built from, so a button added later is
    /// covered without being mentioned here. A button that looks usable and does nothing is
    /// worse than one that is visibly not available.
    /// </remarks>
    private void UpdateButtons()
    {
        var row = CurrentRow();
        var actionable = RowFacts.IsActionable(row);
        var everything = !string.IsNullOrWhiteSpace(_session.Config.EverythingPath);

        foreach (var button in Toolbar.Buttons)
        {
            if (button is null || !_buttons.TryGetValue(button.Key, out var control))
            {
                continue;
            }

            control.IsEnabled = button.Key switch
            {
                "OpenFolder" or "CopyFolder" => actionable,
                "OpenUrl" or "CopyUrl" => actionable && RowFacts.ItemId(row) is not null && _serverId.Length > 0,
                "EverythingSeries" => actionable && everything && RowFacts.SeriesName(row) is not null,
                "EverythingSeason" => actionable && everything && RowFacts.FolderName(row) is not null,
                "Remove" => _canRemove && Removal.Collect(SelectedRows()).Count > 0,
                _ => !button.NeedsRow || actionable
            };
        }
    }

    private void OnToolbarClick(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: ToolbarButton button })
        {
            return;
        }

        var row = CurrentRow();
        switch (button.Key)
        {
            case "Refresh":
                RefreshAll();
                break;

            case "RefreshTab":
                var scanKey = CurrentPage()?.Definition.ScanKey;
                if (scanKey is not null) { StartScan(scanKey); }
                break;

            case "OpenFolder":
                OpenFolderFor(row);
                break;

            case "CopyFolder":
                CopyToClipboard(ToWindowsPath(RowFacts.Path(row)) ?? RowFacts.Path(row), "StCopiedFolder");
                break;

            case "OpenUrl":
                if (ItemUrl(row) is { } url) { StartDetached(url, null); }
                break;

            case "CopyUrl":
                CopyToClipboard(ItemUrl(row), "StCopiedUrl");
                break;

            case "EverythingSeries":
                Everything(RowFacts.SeriesName(row));
                break;

            case "EverythingSeason":
                Everything(RowFacts.FolderName(row));
                break;

            case "Remove":
                RemoveSelected();
                break;
        }
    }

    /// <summary>
    /// Removes the selected entries from Jellyfin's database, after asking.
    /// </summary>
    /// <remarks>
    /// The disk is held against the paths HERE, not when the scan ran. Minutes can pass in
    /// between and a folder can come back - and if any of them has, the whole thing is
    /// refused rather than those rows skipped, because a selection that stale cannot be
    /// trusted anywhere else either.
    /// </remarks>
    private void RemoveSelected()
    {
        var victims = Removal.Collect(SelectedRows());
        if (victims.Count == 0)
        {
            Status_Text.Text = Lang.T("RemoveNothingSelected");
            return;
        }

        var blocked = Removal.BackOnDisk(victims);
        if (!Removal.Confirm(this, Lang, victims, blocked, _zoom))
        {
            Status_Text.Text = Lang.T("StRemoveCancelled");
            return;
        }

        var scanKey = CurrentPage()?.Definition.ScanKey;
        Status_Text.Text = Lang.T("RemoveProgress", 0, victims.Count, string.Empty);

        Task.Run(() => Removal.Run(
                _session.Client,
                victims,
                (i, v) => Dispatcher.InvokeAsync(
                    () => Status_Text.Text = Lang.T("RemoveProgress", i + 1, victims.Count, v.Name))))
            .ContinueWith(
                task => Dispatcher.InvokeAsync(() =>
                {
                    if (!task.IsCompletedSuccessfully)
                    {
                        Log.Err("removal failed: " + (task.Exception?.GetBaseException().Message ?? "unknown"));
                        return;
                    }

                    Status_Text.Text = Removal.Describe(Lang, task.Result);

                    // Straight back to the server rather than striking the rows out here: the
                    // list is only worth anything if it says what the library says now, and
                    // removing a parent can make Jellyfin invent children.
                    if (scanKey is not null) { StartScan(scanKey); }
                }),
                TaskScheduler.Default);
    }

    private string? ItemUrl(object? row)
    {
        var id = RowFacts.ItemId(row);
        return id is null || _serverId.Length == 0
            ? null
            : _session.Config.ServerUrl + "/web/#/details?id=" + id + "&serverId=" + _serverId;
    }

    /// <summary>Runs Everything with a search term.</summary>
    /// <param name="term">What to look for.</param>
    /// <remarks>
    /// <c>-newwindow -search</c>, the same call the PowerShell tool makes, so a search opens
    /// beside whatever is already up rather than replacing it.
    /// </remarks>
    private void Everything(string? term)
    {
        var exe = _session.Config.EverythingPath;
        if (string.IsNullOrWhiteSpace(exe) || string.IsNullOrWhiteSpace(term))
        {
            return;
        }

        StartDetached(exe, ["-newwindow", "-search", term]);
    }

    /// <summary>Copies something and says so.</summary>
    /// <param name="text">What goes on the clipboard.</param>
    /// <param name="statusKey">The status line, as a language key.</param>
    /// <param name="statusArg">
    /// What to name in the status line. Defaults to the copied text, which is right for a
    /// path or a URL and wrong for anything that spans several lines.
    /// </param>
    private void CopyToClipboard(string? text, string statusKey, string? statusArg = null)
    {
        if (string.IsNullOrEmpty(text))
        {
            return;
        }

        try
        {
            Clipboard.SetText(text);
            Status_Text.Text = Lang.T(statusKey, statusArg ?? text);
        }
        catch (System.Runtime.InteropServices.COMException ex)
        {
            // The clipboard is a shared, single-owner resource: another process holding it
            // makes this fail for a moment and for no fault of ours.
            Status_Text.Text = Lang.T("StClipboardError", ex.Message);
        }
    }

    private static void StartDetached(string fileName, string[]? arguments)
    {
        var info = new ProcessStartInfo(fileName) { UseShellExecute = true };
        foreach (var argument in arguments ?? [])
        {
            info.ArgumentList.Add(argument);
        }

        Process.Start(info);
    }

    // ---- the zoom ---------------------------------------------------------------------

    private void OnPreviewKeyDown(object sender, KeyEventArgs e)
    {
        if ((Keyboard.Modifiers & ModifierKeys.Control) != ModifierKeys.Control)
        {
            return;
        }

        switch (e.Key)
        {
            case Key.OemPlus or Key.Add:
                SetZoom(_zoom.ScaleX + 0.1);
                e.Handled = true;
                break;

            case Key.OemMinus or Key.Subtract:
                SetZoom(_zoom.ScaleX - 0.1);
                e.Handled = true;
                break;

            case Key.D0 or Key.NumPad0:
                SetZoom(1.0);
                e.Handled = true;
                break;
        }
    }

    private void OnPreviewMouseWheel(object sender, MouseWheelEventArgs e)
    {
        if ((Keyboard.Modifiers & ModifierKeys.Control) != ModifierKeys.Control)
        {
            return;
        }

        SetZoom(_zoom.ScaleX + (e.Delta > 0 ? 0.1 : -0.1));
        e.Handled = true;
    }

    private void SetZoom(double factor)
    {
        var clamped = Math.Round(Math.Clamp(factor, MinZoom, MaxZoom), 2);
        _zoom.ScaleX = clamped;
        _zoom.ScaleY = clamped;
        ZoomLabel.Text = ((int)Math.Round(clamped * 100)).ToString(CultureInfo.InvariantCulture) + " %";
    }

    // ---- remembered state --------------------------------------------------------------

    private void RestoreState()
    {
        if (_state.Number("Width") is { } w && w > 200) { Width = w; }
        if (_state.Number("Height") is { } h && h > 200) { Height = h; }
        if (_state.Number("Left") is { } l && _state.Number("Top") is { } t)
        {
            // Only when it lands somewhere visible. A window restored onto a screen that is
            // no longer attached is a window nobody can reach.
            if (SystemParameters.VirtualScreenWidth > 0
                && l > SystemParameters.VirtualScreenLeft - 100
                && t > SystemParameters.VirtualScreenTop - 100
                && l < SystemParameters.VirtualScreenLeft + SystemParameters.VirtualScreenWidth
                && t < SystemParameters.VirtualScreenTop + SystemParameters.VirtualScreenHeight)
            {
                WindowStartupLocation = WindowStartupLocation.Manual;
                Left = l;
                Top = t;
            }
        }

        SetZoom(_state.Number("Zoom") ?? 1.0);
        if (_state.Flag("Maximized")) { this.WindowState = System.Windows.WindowState.Maximized; }

        foreach (var page in _pages.Values)
        {
            page.RestoreColumns(_state);
        }
    }

    private void SaveState()
    {
        var maximized = this.WindowState == System.Windows.WindowState.Maximized;
        _state.Set("Maximized", maximized);

        // RestoreBounds rather than the live values: while maximized, Width and Height are
        // the screen's, and saving those would lose the size the window had before.
        var bounds = maximized ? RestoreBounds : new Rect(Left, Top, Width, Height);
        if (bounds.Width > 0 && bounds.Height > 0)
        {
            _state.Set("Left", bounds.Left);
            _state.Set("Top", bounds.Top);
            _state.Set("Width", bounds.Width);
            _state.Set("Height", bounds.Height);
        }

        _state.Set("Zoom", _zoom.ScaleX);
        foreach (var page in _pages.Values)
        {
            page.SaveColumns(_state);
        }

        _state.Save();
    }

    // ---- the app log --------------------------------------------------------------------

    private void OnLogWritten(LogEntry entry)
    {
        // Raised from whichever thread wrote the line. An ObservableCollection touched off
        // the UI thread throws, so the marshalling happens here - the log itself must not
        // know about a dispatcher, because it has to work before there is a window and in
        // the console-only case there never is one.
        Dispatcher.InvokeAsync(() =>
        {
            _appLog.Add(entry);
            UpdateAppLogHeader();
        });
    }

    /// <summary>
    /// Writes the app-log tab header as "App log (412/3/1)" with each number in its colour.
    /// </summary>
    /// <remarks>
    /// All three numbers always shown, zeros included, so the position always means the same
    /// thing - "(412/3)" would leave the reader guessing whether the 3 is warnings or errors.
    /// A TabItem.Header takes any element, so this is three Runs rather than one string that
    /// could only have one colour.
    /// </remarks>
    private void UpdateAppLogHeader()
    {
        if (_appLogHeader is null)
        {
            return;
        }

        var inv = CultureInfo.InvariantCulture;
        _appLogHeader.Inlines.Clear();
        _appLogHeader.Inlines.Add(new Run(Lang.T("TabAppLogHeader") + " ("));
        _appLogHeader.Inlines.Add(new Run(Log.Count.ToString(inv)));
        _appLogHeader.Inlines.Add(new Run("/"));
        _appLogHeader.Inlines.Add(new Run(Log.WarnCount.ToString(inv))
        {
            Foreground = Brushes.DarkOrange,
            FontWeight = Log.WarnCount > 0 ? FontWeights.Bold : FontWeights.Normal
        });
        _appLogHeader.Inlines.Add(new Run("/"));
        _appLogHeader.Inlines.Add(new Run(Log.ErrCount.ToString(inv))
        {
            Foreground = Brushes.Firebrick,
            FontWeight = Log.ErrCount > 0 ? FontWeights.Bold : FontWeights.Normal
        });
        _appLogHeader.Inlines.Add(new Run(")"));

        // A background of its own, so it reads as a different KIND of tab among eleven that
        // all list findings - and one that changes with the worst thing in it, because a
        // number in a header is only noticed by someone already looking at it.
        if (_appLogTab is not null)
        {
            _appLogTab.Background = Log.Worst() switch
            {
                LogLevel.Err => new SolidColorBrush(Color.FromRgb(0xFF, 0xCD, 0xD2)),
                LogLevel.Warn => new SolidColorBrush(Color.FromRgb(0xFF, 0xE0, 0xB2)),
                _ => new SolidColorBrush(Color.FromRgb(0xDC, 0xE6, 0xF2))
            };
        }
    }

    private void UpdateStatus()
    {
        if (_running.Count == 0)
        {
            _tick.Stop();
            Status_Progress.Visibility = Visibility.Collapsed;
            Status_Text.Text = Lang.T("StReady");
            return;
        }

        var parts = _running
            .Select(r => r.Key + (string.IsNullOrEmpty(r.Value.Phase) ? string.Empty : ": " + r.Value.Phase))
            .ToList();
        Status_Text.Text = string.Join("   |   ", parts);

        var done = _running.Values.Sum(s => Math.Max(s.Done, 0));
        var total = _running.Values.Sum(s => Math.Max(s.Total, 0));
        Status_Progress.Visibility = Visibility.Visible;
        Status_Progress.IsIndeterminate = total <= 0;
        if (total > 0)
        {
            Status_Progress.Maximum = total;
            Status_Progress.Value = Math.Min(done, total);
        }
    }

    // ---- opening things -----------------------------------------------------------------

    private void OnRowDoubleClick(object sender, MouseButtonEventArgs e)
        => OpenFolderFor((sender as DataGrid)?.SelectedItem);

    private void OpenFolderFor(object? row)
    {
        if (!RowFacts.IsActionable(row))
        {
            Status_Text.Text = Lang.T("StDblRow");
            return;
        }

        // A missing episode has no file, so there is no path on the row - the folder to open
        // is its season's, which only the server knows. Fetched off the UI thread, because a
        // double-click that freezes the window for a round trip reads as a hang.
        if (row is MissingRow missing)
        {
            var seasonId = missing.SeasonId;
            Task.Run(() => _session.Client.GetJson<PathOnly>("/Items/" + seasonId + "?fields=Path").Path)
                .ContinueWith(
                    t => Dispatcher.InvokeAsync(() => OpenFolder(t.IsCompletedSuccessfully ? t.Result : null)),
                    TaskScheduler.Default);
            return;
        }

        OpenFolder(RowFacts.Path(row));
    }

    private void OpenFolder(string? jellyfinPath)
    {
        var win = ToWindowsPath(jellyfinPath);
        if (win is null)
        {
            Status_Text.Text = Lang.T("StNoMapping", jellyfinPath ?? string.Empty);
            return;
        }

        // /select, wants the item itself; without it Explorer opens the item as a folder,
        // which fails for a file. Not through StartDetached: the comma and the quotes are
        // one argument to Explorer and ArgumentList would quote them apart.
        Process.Start(new ProcessStartInfo("explorer.exe", "/select,\"" + win + "\"") { UseShellExecute = true });
    }

    private string? ToWindowsPath(string? jellyfinPath) => _paths.ToWindows(jellyfinPath);

    private sealed class PathOnly
    {
        public string? Path { get; set; }
    }

    private sealed class SystemInfo
    {
        public string? Id { get; set; }
    }

    /// <summary>
    /// One built tab, and everything needed to fill it again later.
    /// </summary>
    private sealed class TabPage(
        TabDefinition definition,
        string header,
        TabItem item,
        DataGrid grid,
        TextBlock message,
        TextBox filter,
        GroupStyle? groupStyle)
    {
        private ICollectionView? _view;

        /// <summary>Gets what this tab is.</summary>
        public TabDefinition Definition { get; } = definition;

        /// <summary>Gets the row the user has picked, or null.</summary>
        public object? SelectedRow => grid.SelectedItem;

        /// <summary>Gets every picked row - the grids allow more than one.</summary>
        public IReadOnlyList<object> SelectedRows => grid.SelectedItems.Cast<object>().ToList();

        /// <summary>Gets every row in the tab, picked or not. For the offscreen preview.</summary>
        public IReadOnlyList<object> AllRows =>
            (grid.ItemsSource as System.Collections.IEnumerable)?.Cast<object>().ToList() ?? [];

        /// <summary>Shows a line of text instead of the grid.</summary>
        /// <param name="text">What to say.</param>
        public void ShowMessage(string text)
        {
            message.Text = text;
            message.Visibility = Visibility.Visible;
            grid.Visibility = Visibility.Collapsed;
        }

        /// <summary>
        /// Puts a scan's rows into the grid.
        /// </summary>
        /// <param name="rows">What the scan found.</param>
        /// <remarks>
        /// <para>
        /// ItemsSource FIRST, grouping after, with a layout pass in between. A DataGrid sizes
        /// its columns on realized rows, and with the groups already in place at bind time
        /// there are none yet - every column collapses to about 20 px and stays there.
        /// </para>
        /// <para>
        /// Placeholder rows exist only so an empty group keeps its header. They are not
        /// findings and must not inflate the count in the tab header.
        /// </para>
        /// </remarks>
        public void Bind(IReadOnlyList<IScanRow> rows)
        {
            message.Visibility = Visibility.Collapsed;
            grid.Visibility = Visibility.Visible;

            _view = CollectionViewSource.GetDefaultView(rows);
            grid.ItemsSource = _view;
            grid.UpdateLayout();

            if (groupStyle is not null && Definition.GroupBy.Count > 0)
            {
                _view.GroupDescriptions.Clear();
                foreach (var path in Definition.GroupBy)
                {
                    _view.GroupDescriptions.Add(new PropertyGroupDescription(path));
                }

                // One GroupStyle covers every level: WPF uses entry N for level N and falls
                // back to the last one, so the season headings get the same expander as the
                // series headings without a second copy of it.
                if (grid.GroupStyle.Count == 0)
                {
                    grid.GroupStyle.Add(groupStyle);
                }
            }

            ApplyFilter();

            var found = rows.Count(r => !r.IsPlaceholder);
            item.Header = string.Create(CultureInfo.InvariantCulture, $"{header} ({found})");
        }

        /// <summary>
        /// Hides the rows that do not contain what was typed in the search box.
        /// </summary>
        /// <remarks>
        /// Over the columns this tab actually SHOWS, plus its group headings - not over every
        /// property of the row. Searching hidden fields finds rows for reasons the reader
        /// cannot see, which reads as the filter being broken. Placeholders always stay, or
        /// an empty group would lose its heading the moment anything was typed.
        /// </remarks>
        public void ApplyFilter()
        {
            if (_view is null)
            {
                return;
            }

            var needle = filter.Text.Trim();
            if (needle.Length == 0)
            {
                _view.Filter = null;
                _view.Refresh();
                return;
            }

            var paths = Definition.Columns.Select(c => c.Binding)
                .Concat(Definition.GroupBy)
                .Distinct(StringComparer.Ordinal)
                .ToList();

            _view.Filter = candidate =>
            {
                if (candidate is IScanRow { IsPlaceholder: true })
                {
                    return true;
                }

                var type = candidate.GetType();
                foreach (var path in paths)
                {
                    var value = type.GetProperty(path)?.GetValue(candidate)?.ToString();
                    if (value is not null && value.Contains(needle, StringComparison.CurrentCultureIgnoreCase))
                    {
                        return true;
                    }
                }

                return false;
            };

            _view.Refresh();
        }

        /// <summary>Puts back the column widths from the last run.</summary>
        /// <param name="state">The remembered state.</param>
        public void RestoreColumns(WindowSettings state)
        {
            var widths = state.Columns(grid.Name);
            foreach (var column in grid.Columns.OfType<DataGridTextColumn>())
            {
                if (column.Binding is Binding binding
                    && binding.Path?.Path is { } path
                    && widths.TryGetValue(path, out var width))
                {
                    column.Width = width;
                }
            }
        }

        /// <summary>Remembers the column widths.</summary>
        /// <param name="state">Where to put them.</param>
        public void SaveColumns(WindowSettings state)
        {
            var widths = new Dictionary<string, double>(StringComparer.Ordinal);
            foreach (var column in grid.Columns.OfType<DataGridTextColumn>())
            {
                if (column.Binding is Binding binding
                    && binding.Path?.Path is { } path
                    && column.ActualWidth > 0)
                {
                    widths[path] = column.ActualWidth;
                }
            }

            if (widths.Count > 0)
            {
                state.SetColumns(grid.Name, widths);
            }
        }
    }
}
