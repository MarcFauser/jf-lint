#nullable enable

using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Threading;

namespace JfLint.Ui;

/// <summary>
/// The window. Builds itself from <see cref="TabRegistry"/> and fills itself from
/// <see cref="ScanRegistry"/>.
/// </summary>
/// <remarks>
/// Nothing in here knows the name of a tab or the order of the tabs. Everything walks the
/// table, which is the whole reason the table exists.
/// </remarks>
public partial class MainWindow : Window
{
    private readonly Session _session;
    private readonly Dictionary<string, TabPage> _pages = new(StringComparer.Ordinal);
    private readonly Dictionary<string, ScanState> _running = new(StringComparer.OrdinalIgnoreCase);
    private readonly ObservableCollection<LogEntry> _appLog = [];
    private readonly DispatcherTimer _tick = new() { Interval = TimeSpan.FromMilliseconds(200) };
    private IReadOnlyList<PathMapping> _mappings = [];
    private TextBlock? _appLogHeader;
    private TabItem? _appLogTab;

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

        foreach (var tab in TabRegistry.All)
        {
            _pages[tab.Key] = BuildTab(tab);
        }

        // Everything already written before the window existed, then every line after it.
        // Subscribing without the snapshot would lose the config and connection lines, which
        // are the ones worth seeing when something went wrong at startup.
        foreach (var entry in Log.Snapshot()) { _appLog.Add(entry); }
        Log.Written += OnLogWritten;

        _tick.Tick += (_, _) => UpdateStatus();
        Loaded += OnLoaded;
        Closed += (_, _) => Log.Written -= OnLogWritten;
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

    private Lang Lang => _session.Lang;

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        _tick.Start();

        // The path mappings are the config's own code and touch the network, so they are
        // fetched off the UI thread even though it is only ~0.1 s. A window that is frozen
        // before it has drawn once looks broken, however briefly.
        Task.Run(() => _session.User.GetPathMappings())
            .ContinueWith(
                t => _mappings = t.IsCompletedSuccessfully ? t.Result : [],
                TaskScheduler.Default);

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
    /// than all of them at the end: the log scan takes a fraction of a second and the disk
    /// one takes seconds, and waiting for the slowest to show the fastest is a window that
    /// looks empty for no reason.
    /// </remarks>
    private void StartScan(string scanKey)
    {
        var state = new ScanState();
        _running[scanKey] = state;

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
        if (_running.Count == 0)
        {
            AllScansFinished?.Invoke();
        }
    }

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
            Margin = new Thickness(8, 6, 8, 6),
            Foreground = Brushes.DimGray
        };

        var layout = new DockPanel();
        DockPanel.SetDock(hint, Dock.Top);
        DockPanel.SetDock(message, Dock.Top);
        layout.Children.Add(hint);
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
            page = new TabPage(Lang.T(tab.HeaderKey), item, grid, message, null, tab.GroupBy);
            UpdateAppLogHeader();
        }
        else
        {
            foreach (var column in tab.Columns)
            {
                grid.Columns.Add(BuildColumn(column));
            }

            grid.MouseDoubleClick += OnRowDoubleClick;
            item.Header = Lang.T(tab.HeaderKey);
            page = new TabPage(
                Lang.T(tab.HeaderKey), item, grid, message,
                (GroupStyle)FindResource("Group_Findings"), tab.GroupBy);
        }

        return page;
    }

    private DataGridTextColumn BuildColumn(ColumnSpec spec) => new()
    {
        Header = Lang.T(spec.HeaderKey),
        Binding = new Binding(spec.Binding),
        Width = spec.Width,
        MinWidth = 60,
        ElementStyle = (Style)FindResource("Text_Ellipsis"),

        // The finding column is sorted by SortKey rather than by its own text: the text is
        // written for a reader, the key carries the order the scan meant.
        SortMemberPath = spec.Binding == nameof(Row.Finding) ? nameof(Row.SortKey) : spec.Binding
    };

    private void BuildAppLogColumns(DataGrid grid)
    {
        var ellipsis = (Style)FindResource("Text_Ellipsis");
        grid.Columns.Add(new DataGridTextColumn
        {
            Header = Lang.T("ColWhen"), Binding = new Binding(nameof(LogEntry.When)),
            Width = 90, ElementStyle = ellipsis
        });
        grid.Columns.Add(new DataGridTextColumn
        {
            Header = Lang.T("ColLogLevel"), Binding = new Binding(nameof(LogEntry.Level)),
            Width = 70, ElementStyle = ellipsis
        });
        grid.Columns.Add(new DataGridTextColumn
        {
            Header = Lang.T("ColMessage"), Binding = new Binding(nameof(LogEntry.Text)),
            Width = 900, ElementStyle = ellipsis
        });
    }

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

        // A background of its own, so it reads as a different KIND of tab among seven that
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

    /// <summary>
    /// Opens the folder a row points at.
    /// </summary>
    /// <remarks>
    /// The row carries the path as Jellyfin stores it - that is the string that stands in the
    /// database - so it is translated here, on demand, rather than stored twice.
    /// </remarks>
    private void OnRowDoubleClick(object sender, System.Windows.Input.MouseButtonEventArgs e)
    {
        if (sender is not DataGrid grid)
        {
            return;
        }

        // A missing episode has no file, so there is no path on the row - the folder to open
        // is its season's, which only the server knows. Fetched off the UI thread, because a
        // double-click that freezes the window for a round trip reads as a hang.
        if (grid.SelectedItem is Scans.MissingRow missing)
        {
            var seasonId = missing.SeasonId;
            Task.Run(() => _session.Client.GetJson<PathOnly>("/Items/" + seasonId + "?fields=Path").Path)
                .ContinueWith(
                    t => Dispatcher.InvokeAsync(() => OpenFolder(t.IsCompletedSuccessfully ? t.Result : null)),
                    TaskScheduler.Default);
            return;
        }

        if (grid.SelectedItem is not Row row || row.IsPlaceholder)
        {
            Status_Text.Text = Lang.T("StDblRow");
            return;
        }

        OpenFolder(row.JellyfinFolder);
    }

    private void OpenFolder(string? jellyfinPath)
    {
        var win = ToWindowsPath(jellyfinPath ?? string.Empty);
        if (win is null)
        {
            Status_Text.Text = Lang.T("StNoMapping", jellyfinPath ?? string.Empty);
            return;
        }

        // /select, wants the item itself; without it Explorer opens the item as a folder,
        // which fails for a file.
        Process.Start(new ProcessStartInfo("explorer.exe", "/select,\"" + win + "\"")
        {
            UseShellExecute = true
        });
    }

    private string? ToWindowsPath(string jellyfinPath)
    {
        if (string.IsNullOrEmpty(jellyfinPath))
        {
            return null;
        }

        // Longest prefix first, so a mapping nested inside another one still wins.
        foreach (var m in _mappings.OrderByDescending(m => m.JellyfinPath.Length))
        {
            if (jellyfinPath.StartsWith(m.JellyfinPath, StringComparison.OrdinalIgnoreCase))
            {
                return (m.LocalPath + jellyfinPath[m.JellyfinPath.Length..])
                    .Replace('/', '\\').TrimEnd('\\');
            }
        }

        return null;
    }

    private sealed class PathOnly
    {
        public string? Path { get; set; }
    }

    /// <summary>
    /// One built tab, and everything needed to fill it again later.
    /// </summary>
    private sealed class TabPage(
        string header,
        TabItem item,
        DataGrid grid,
        TextBlock message,
        GroupStyle? groupStyle,
        IReadOnlyList<string> groupBy)
    {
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

            var view = CollectionViewSource.GetDefaultView(rows);
            grid.ItemsSource = view;
            grid.UpdateLayout();

            if (groupStyle is not null && groupBy.Count > 0)
            {
                view.GroupDescriptions.Clear();
                foreach (var path in groupBy)
                {
                    view.GroupDescriptions.Add(new PropertyGroupDescription(path));
                }

                // One GroupStyle covers every level: WPF uses entry N for level N and falls
                // back to the last one, so the season headings get the same expander as the
                // series headings without a second copy of it.
                if (grid.GroupStyle.Count == 0)
                {
                    grid.GroupStyle.Add(groupStyle);
                }
            }

            var found = rows.Count(r => !r.IsPlaceholder);
            item.Header = string.Create(CultureInfo.InvariantCulture, $"{header} ({found})");
        }
    }
}
