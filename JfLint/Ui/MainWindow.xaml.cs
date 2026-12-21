#nullable enable

using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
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

    /// <summary>Where the audio language picked in its tab is remembered between runs.</summary>
    private const string AudioLanguageStateKey = "AudioLanguage";

    private readonly Session _session;
    private readonly Dictionary<string, TabPage> _pages = new(StringComparer.Ordinal);
    private readonly Dictionary<string, Button> _buttons = new(StringComparer.Ordinal);

    /// <summary>The caption inside each toolbar button, for the ones that change.</summary>
    /// <remarks>
    /// Only the restart button uses it, but it is filled for all of them by the one method
    /// that builds them - a lookup that is filled where the buttons are made cannot fall
    /// behind them, and reaching into a button's content to find its second child would.
    /// </remarks>
    private readonly Dictionary<string, TextBlock> _buttonLabels = new(StringComparer.Ordinal);
    private readonly Dictionary<string, ScanState> _running = new(StringComparer.OrdinalIgnoreCase);
    private readonly ObservableCollection<LogEntry> _appLog = [];
    private readonly DispatcherTimer _tick = new() { Interval = TimeSpan.FromMilliseconds(200) };

    /// <summary>Keeps the count in the restart button roughly current.</summary>
    /// <remarks>
    /// 30 seconds: the number is there to say "somebody is watching, think twice", and for
    /// that it need not be to the second. Anything faster would be a request a minute at rest
    /// for a button most sessions never press.
    /// </remarks>
    private readonly DispatcherTimer _sessionPoll = new() { Interval = TimeSpan.FromSeconds(30) };

    /// <summary>Watches Jellyfin's own library scan, for the banner.</summary>
    /// <remarks>
    /// Five seconds, as in the PowerShell tool: this one is worth being current, because
    /// while a scan runs the numbers in the tabs are unreliable and somebody reading them
    /// should be told before they act on them, not half a minute later.
    /// </remarks>
    private readonly DispatcherTimer _scanPoll = new() { Interval = TimeSpan.FromSeconds(5) };

    /// <summary>Whether the last poll found a library scan in progress.</summary>
    private bool _scanWasRunning;

    /// <summary>Whether the cache-clear offer is standing and must not be taken away.</summary>
    private bool _forgetOffered;

    /// <summary>
    /// Collapses a burst of keystrokes in the global search into one pass.
    /// </summary>
    /// <remarks>
    /// 200 ms: long enough that ordinary typing produces one pass rather than one per letter,
    /// short enough that it does not feel like waiting for an answer.
    /// </remarks>
    private readonly DispatcherTimer _searchDebounce = new() { Interval = TimeSpan.FromMilliseconds(200) };
    private readonly WindowSettings _state = WindowSettings.Load();
    private readonly ScaleTransform _zoom;

    /// <summary>The audio-language check's last fetch, for regrouping under another language.</summary>
    private readonly AudioTrackCache _audioCache = new();

    /// <summary>
    /// Checks whose language was changed while they ran, to be regrouped once they finish.
    /// </summary>
    /// <remarks>
    /// Otherwise a language picked during the two-minute HTTP fetch would be dropped: StartScan
    /// refuses a check already on its way, and the run in flight groups by the language it was
    /// started with.
    /// </remarks>
    private readonly HashSet<string> _regroupAfter = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>Every search box in the window, filled by the one method that wires them.</summary>
    /// <remarks>
    /// A list, but not a hand-written one: nothing is added here except by
    /// <see cref="WireSearchBox"/>, so a box that exists and a box that is in here cannot
    /// come apart.
    /// </remarks>
    private readonly List<TextBox> _searchBoxes = [];

    /// <summary>Whether a box holds a regular expression rather than words, one answer each.</summary>
    /// <remarks>
    /// One mode per box, not one for the tool. It used to be shared, on the argument that two
    /// boxes reading the same text differently is a question nobody should have to ask - but
    /// the boxes do different jobs. The global box hunts across every tab and is where a
    /// pattern earns its keep; a tab filter is usually three letters to narrow a list. Sharing
    /// the switch meant turning it on in one place silently turned it on in the other, which
    /// is what a control changing a control somewhere else always looks like: a fault.
    /// </remarks>
    private readonly Dictionary<TextBox, bool> _regexSearch = [];

    /// <summary>Where each box's mode is remembered between runs.</summary>
    private readonly Dictionary<TextBox, string> _regexStateKey = [];

    /// <summary>
    /// The zoom percentage beside the view controls.
    /// </summary>
    /// <remarks>
    /// A field rather than the last TextBlock found in the toolbar, which is what it used to
    /// be: that lookup was right only while nothing else in there was a TextBlock, and the
    /// tab-strip button's caption is one.
    /// </remarks>
    private readonly TextBlock _zoomLabel = new()
    {
        VerticalAlignment = VerticalAlignment.Center,
        Margin = new Thickness(4, 0, 8, 0)
    };
    private PathMap _paths = PathMap.Empty;
    private TextBlock? _appLogHeader;
    private TabItem? _appLogTab;
    private string _serverId = string.Empty;
    private string? _serverName;
    private bool _canRemove;

    /// <summary>
    /// When the sweep now running began, or null when nothing is waiting to be written.
    /// </summary>
    /// <remarks>
    /// A "run" in the history is one SWEEP, not one window: the start and the Refresh button
    /// go through the same RefreshAll and both deserve a data point, because a refresh after
    /// fixing something is exactly the moment worth plotting. Armed when scanning begins,
    /// consumed when the last scan finishes, so a sweep that starts more scans while others
    /// are still running still writes exactly one row.
    /// </remarks>
    private DateTime? _sweepStartedUtc;

    /// <summary>Whether the sweep now running covers every tab or only one.</summary>
    private bool _sweepIsFull;

    /// <summary>
    /// The library fetched once for the sweep now running, or null outside one.
    /// </summary>
    /// <remarks>
    /// Created by <see cref="RefreshAll"/> and left null by a single-tab refresh, which is
    /// the whole distinction: sharing pays when ten scans want the same rows and costs when
    /// one does. Measured 2026-09-18 - the shared fetch is 56.5 s against 33 s for a scan's
    /// own narrow query, and replaces ten of them totalling 346.2 s.
    /// <para>
    /// Replaced rather than cleared at the end: the next sweep gets a new one, so nothing can
    /// read a snapshot from the sweep before. A field that is nulled on completion would have
    /// the same effect and one more order to get wrong.
    /// </para>
    /// </remarks>
    private LibrarySnapshot? _sweepSnapshot;

    /// <summary>
    /// Initializes a new instance of the <see cref="MainWindow"/> class.
    /// </summary>
    /// <param name="session">The connection, settings and texts.</param>
    public MainWindow(Session session)
    {
        _session = session;
        InitializeComponent();

        TabRegistry.Verify();
        Title = AppInfo.Title + "  -  " + session.Config.ServerUrl;
        _zoom = (ScaleTransform)FindName("Zoom");

        BuildToolbar();
        foreach (var tab in TabRegistry.All)
        {
            _pages[tab.Key] = BuildTab(tab);
        }

        // Every tooltip gets the window's own transform, because a tooltip lives in its own
        // popup window and is therefore not a visual child of the zoomed content - it stays
        // at 100 % otherwise. Measured: 282x26 px at 100 % and at 140 % alike until it was
        // given one.
        //
        // Through a class handler and NOT through an implicit Style, which is how this was
        // written first and how it crashed. A Style FREEZES its setter values when it is
        // sealed, and it is sealed the first time it is applied - so the first tooltip shown
        // turned the window's shared ScaleTransform read-only, and the next Ctrl+MouseWheel
        // died with "Cannot set a property ... because it is in a read-only state". Measured
        // in isolation: fresh transform unfrozen, unfrozen after going into a Setter, frozen
        // the moment Style.Seal() runs.
        //
        // The handler assigns the property directly, which does not freeze anything, and it
        // catches every tooltip there will ever be - cells, buttons, anything added later.
        // Fully qualified: every FrameworkElement has a ToolTip PROPERTY, so a bare
        // "ToolTip.OpenedEvent" inside a Window binds to this.ToolTip - which is an object -
        // rather than to the type.
        EventManager.RegisterClassHandler(
            typeof(System.Windows.Controls.ToolTip),
            System.Windows.Controls.ToolTip.OpenedEvent,
            new RoutedEventHandler((sender, _) =>
            {
                if (sender is System.Windows.Controls.ToolTip tip)
                {
                    tip.LayoutTransform = _zoom;
                }
            }));

        // Everything already written before the window existed, then every line after it.
        // Subscribing without the snapshot would lose the config and connection lines, which
        // are the ones worth seeing when something went wrong at startup.
        foreach (var entry in Log.Snapshot()) { _appLog.Add(entry); }
        Log.Written += OnLogWritten;

        WireSearchBox(Search_Global, "SearchAll", "SearchAllTip", "Global");

        // Debounced, and not out of politeness. Applying a needle to every tab eagerly cost
        // 677 ms measured across all thirteen, so typing five letters would have frozen the
        // window for three seconds. The timer collapses a burst of keystrokes into one pass.
        Search_Global.TextChanged += (_, _) =>
        {
            _searchDebounce.Stop();
            _searchDebounce.Start();
        };
        _searchDebounce.Tick += (_, _) =>
        {
            _searchDebounce.Stop();
            ApplyGlobalSearch();
        };

        _tick.Tick += (_, _) => UpdateStatus();
        _sessionPoll.Tick += (_, _) => PollSessions();
        _scanPoll.Tick += (_, _) => PollLibraryScan();
        Tabs_Main.SelectionChanged += (_, _) =>
        {
            // The tab being looked at is the only one whose view is rebuilt eagerly; the
            // others were counted and marked stale, and catch up here.
            CurrentPage()?.EnsureFiltered();
            UpdateButtons();
        };
        PreviewKeyDown += OnPreviewKeyDown;
        PreviewMouseWheel += OnPreviewMouseWheel;
        Loaded += OnLoaded;
        Closing += (_, _) =>
        {
            _sessionPoll.Stop();
            _scanPoll.Stop();
            SaveState();
        };
        Closed += (_, _) => Log.Written -= OnLogWritten;

        RestoreState();
        UpdateButtons();
    }

    // ---- the search boxes -----------------------------------------------------------------

    /// <summary>
    /// Gives one search box its cue text, its clear button and its regex switch.
    /// </summary>
    /// <param name="box">The box.</param>
    /// <param name="cueKey">The language key for the grey text shown while it is empty.</param>
    /// <param name="tipKey">The language key for its tooltip.</param>
    /// <remarks>
    /// <para>
    /// One method for every box there is, because the alternative was measured: the global
    /// box was wired here by hand and the two log tabs built a plain TextBox in
    /// <see cref="BuildTab"/>, so those had no cross, no cue text and no rounded corners -
    /// and nothing said so. That is the same fault as the four hand-written lists of grids
    /// in the PowerShell tool, in a smaller place.
    /// </para>
    /// <para>
    /// The parts live inside the template, so they can only be reached once it has been
    /// applied - which is what Loaded guarantees.
    /// </para>
    /// </remarks>
    private void WireSearchBox(TextBox box, string cueKey, string tipKey, string stateKey)
    {
        // Through Tag, because the cue text is drawn by the template and no user-visible
        // string lives in the XAML.
        box.Tag = Lang.T(cueKey);
        box.ToolTip = Lang.T(tipKey);
        _searchBoxes.Add(box);
        _regexStateKey[box] = "RegexSearch." + stateKey;

        // Escape empties the box. "Only while the caret is in it" is the shape of this rather
        // than a test inside it: the handler hangs on the box, so a key pressed anywhere else
        // never arrives. Clearing goes through Clear() like the cross does, so both routes
        // raise the same TextChanged and re-filter the same way. Which presses count is
        // SearchBox.ShouldClear, where it can be asserted without a window.
        box.PreviewKeyDown += (_, e) =>
        {
            if (!SearchBox.ShouldClear(e.Key, Keyboard.Modifiers, box.Text))
            {
                return;
            }

            box.Clear();
            e.Handled = true;
        };

        box.Loaded += (_, _) =>
        {
            if (box.Template.FindName("PART_Clear", box) is Button clear)
            {
                clear.ToolTip = Lang.T("SearchAllClear");
                clear.Click += (_, _) =>
                {
                    box.Clear();
                    box.Focus();
                };
            }

            if (box.Template.FindName("PART_Regex", box) is ToggleButton toggle)
            {
                toggle.ToolTip = Lang.T("SearchRegex");

                // The stored mode is picked up here rather than during the state load: this
                // runs once the template has been applied, so it does not depend on whether
                // the box was wired before or after the settings were read.
                _regexSearch[box] = _state.Flag(_regexStateKey[box]);
                toggle.IsChecked = _regexSearch[box];
                toggle.Checked += (_, _) => SetRegexSearch(box, true);
                toggle.Unchecked += (_, _) => SetRegexSearch(box, false);
            }

            ShowRegexMode(box);
        };
    }

    /// <summary>
    /// Switches ONE box between plain words and regular expressions.
    /// </summary>
    /// <param name="box">The box whose mode changed.</param>
    /// <param name="on">Whether its contents are one regular expression.</param>
    /// <remarks>
    /// Only that box, and only what that box filters. The global box drives every tab that
    /// takes the global search; a tab's own filter drives that tab. Re-filtering everything
    /// here would undo the point of separating them.
    /// </remarks>
    private void SetRegexSearch(TextBox box, bool on)
    {
        if (IsRegexOn(box) == on)
        {
            return;
        }

        _regexSearch[box] = on;
        ShowRegexMode(box);

        // What is in this box now means something else than it did a moment ago.
        if (ReferenceEquals(box, Search_Global))
        {
            ApplyGlobalSearch();
            return;
        }

        foreach (var page in _pages.Values)
        {
            if (!page.TakesGlobalSearch && ReferenceEquals(page.FilterBox, box))
            {
                page.ApplyFilterAndCount();
            }
        }
    }

    /// <summary>Whether one box reads its text as a pattern.</summary>
    /// <param name="box">The box to ask about.</param>
    /// <returns>True while its switch is on.</returns>
    /// <remarks>
    /// False for a box that has not been through <c>Loaded</c> yet, which is the same answer
    /// the switch itself would give: plain words until told otherwise.
    /// </remarks>
    private bool IsRegexOn(TextBox box) => _regexSearch.TryGetValue(box, out var on) && on;

    /// <summary>Puts a box into the typeface its mode deserves.</summary>
    /// <param name="box">The box.</param>
    /// <remarks>
    /// Monospaced while a pattern is being typed: <c>^Star.*(2019|2020)</c> in a proportional
    /// face is a row of shapes rather than characters one can count brackets in.
    /// </remarks>
    private void ShowRegexMode(TextBox box)
        => box.FontFamily = IsRegexOn(box) ? new FontFamily("Consolas") : SystemFonts.MessageFontFamily;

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
        _sessionPoll.Start();
        PollSessions();

        Warn_Scan.ToolTip = Lang.T("WarnScanTip");
        Btn_Forget.Content = Lang.T("BtnForget");
        Btn_Forget.ToolTip = Lang.T("BtnForgetTip");
        Btn_Forget.Style = (Style)FindResource("Jf_Action_Mark");
        Btn_Forget.Click += (_, _) => ForgetCachedChildren();
        _scanPoll.Start();
        PollLibraryScan();

        // Each toolbar becomes ONE tab stop. Setting that on the ToolBar in the XAML is only
        // half of it: the buttons live in the template's own panel, which navigates Continue
        // and holds that as a local value - so an implicit style for ToolBarPanel loses to
        // it, measured. Reaching the part directly is what works, and it only exists once the
        // template has been applied, which is here.
        //
        // The arrow keys still walk along a bar; that is directional navigation and this does
        // not touch it.
        foreach (var bar in new[] { Toolbar_Main, Toolbar_Right })
        {
            if (bar.Template?.FindName("PART_ToolBarPanel", bar) is DependencyObject panel)
            {
                KeyboardNavigation.SetTabNavigation(panel, KeyboardNavigationMode.Once);
            }
        }

        // Both touch the network, so they happen off the UI thread even though neither takes
        // long. A window that is frozen before it has drawn once looks broken, however
        // briefly, and the path mappings run `net view` against the NAS.
        Task.Run(() => _session.User.GetPathMappings())
            .ContinueWith(
                t => _paths = t.IsCompletedSuccessfully ? new PathMap(t.Result) : PathMap.Empty,
                TaskScheduler.Default);
        Task.Run(() => _session.Client.GetJson<SystemInfo>("/System/Info"))
            .ContinueWith(
                t =>
                {
                    _serverId = t.IsCompletedSuccessfully ? t.Result.Id ?? string.Empty : string.Empty;
                    _serverName = t.IsCompletedSuccessfully ? t.Result.ServerName : null;
                },
                TaskScheduler.Default);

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

        if (!SkipScans)
        {
            RefreshAll();
        }
    }

    private void RefreshAll()
    {
        // Armed before the scans start, so StartScan below finds a sweep already open and
        // does not mistake the first of them for a single-tab refresh.
        _sweepStartedUtc = DateTime.UtcNow;
        _sweepIsFull = true;

        // A fresh one per sweep, and nothing is fetched until a scan actually asks. A sweep
        // that skips the slow checks may never need it, and a 56-second query nobody reads
        // would be worse than not sharing at all.
        _sweepSnapshot = new LibrarySnapshot(_session.Client);

        // A refresh is somebody asking, so a server that was unreachable last time is asked
        // once more. Once. If it refuses again, the first check to find that out saves the
        // other fourteen from finding it out one at a time.
        _session.Client.AllowRetry();

        // Everything except the two that cost minutes - those have a button of their own.
        // Refreshing "all" used to mean walking every disk and downloading the server log,
        // which is not what somebody pressing Refresh after fixing one folder is asking for.
        //
        // And except the four expensive ones when SkipSlowScans is set. Their TABS are still
        // built and still there; only the checks behind them never start, so the tab stays
        // empty and - this is the part that matters - never RAN. WriteHistory only records
        // tabs that ran, so a skipped one is absent from the history rather than a zero, and a
        // zero is the one thing it must not become: "measured, nothing found" and "not
        // measured" have to stay apart in a graph.
        //
        // In that mode they are also put BACK to "not measured" if the button beside this one
        // had since filled them. Two reasons, and the second is the one that is easy to miss:
        // their rows would be from before this refresh, so the window would show two different
        // moments as one; and HasRun left standing keeps "load slow tabs" greyed out, which
        // would leave no way to bring them up to date short of visiting each tab in turn.
        // One that is still running is left alone - it already says "loading", and calling
        // that "not measured" would be untrue for as long as it takes.
        if (SkipSlowScans)
        {
            foreach (var tab in TabRegistry.All.Where(t => t.Slow && t.ScanKey is not null && !t.OnDemand))
            {
                if (_running.ContainsKey(tab.ScanKey!))
                {
                    continue;
                }

                _pages[tab.Key].MarkUnloaded(Lang.T("StNotLoaded"));
            }
        }

        foreach (var scanKey in TabRegistry.All
                     .Where(t => t.ScanKey is not null && !t.OnDemand)
                     .Where(t => !SkipSlowScans || !t.Slow)
                     .Select(t => t.ScanKey!)
                     .Distinct(StringComparer.OrdinalIgnoreCase))
        {
            StartScan(scanKey);
        }

        // StartScan does not touch the buttons, and one of them changed meaning just above.
        UpdateButtons();

        // And the title, for the same reason: MarkUnloaded above may have taken tabs out of
        // the total, and the title has to say "from 7 of 11" before the first scan comes back
        // rather than keep the old, now wrong, number on screen while they run.
        UpdateTitle();
    }

    /// <summary>
    /// Starts one check and fills its tabs when it finishes.
    /// </summary>
    /// <param name="scanKey">Which check.</param>
    /// <param name="viaButton">Whether the tab's own button asked, see <see cref="ScanOptions.ViaButton"/>.</param>
    /// <param name="regroupOnly">Whether only the audio language changed, see <see cref="ScanOptions.RegroupOnly"/>.</param>
    /// <remarks>
    /// The scans run at the same time and each tab fills the moment its own is done, rather
    /// than all of them at the end: the log takes half a second and the disk ones take
    /// several, and waiting for the slowest to show the fastest is a window that looks empty
    /// for no reason.
    /// </remarks>
    private void StartScan(string scanKey, bool viaButton = false, bool regroupOnly = false)
    {
        if (_running.ContainsKey(scanKey))
        {
            return;   // already on its way; starting it twice would just double the traffic
        }

        // Read BEFORE the block below arms the field for the history row. Deciding after it,
        // the field was always set, so a tab's own Refresh got the snapshot of the LAST full
        // sweep - never replaced outside RefreshAll - and showed that sweep's data again.
        // Seen 2026-09-24: "Title belongs elsewhere" still listed A-Team and Cosby Show after
        // both had been fixed; the same rule on the server's current answer gave 0 rows for them.
        var sweepOpen = _sweepStartedUtc.HasValue;

        // A scan started with no sweep open came from a tab's own button. It still gets a
        // row - that is a real measurement of that tab, and often the very moment something
        // was fixed - but marked as partial, so a chart drawing several tabs together can
        // leave it out instead of reading it as "everything else went quiet".
        if (_sweepStartedUtc is null)
        {
            _sweepStartedUtc = DateTime.UtcNow;
            _sweepIsFull = false;

            // The button is somebody asking, so the server gets another chance even if it did
            // not answer a minute ago. Inside a sweep it does not: there the first refused
            // connection stands for the rest, or fifteen checks each pay the connect budget
            // over again.
            _session.Client.AllowRetry();
        }

        var state = new ScanState();
        _running[scanKey] = state;
        _tick.Start();

        foreach (var tab in TabRegistry.For(scanKey))
        {
            _pages[tab.Key].ShowMessage(Lang.T("StLoading"));
            _pages[tab.Key].SetLoading(true);
        }

        // The snapshot only when a SWEEP is open. A single-tab refresh hands null and the
        // scan asks for itself - cheaper with nobody to share with, and the only reading of
        // the Refresh button that is honest.
        var shared = sweepOpen ? _sweepSnapshot : null;

        // Built here, on the UI thread, because the language is read off the window state -
        // and read when the scan STARTS, so a pick made while it runs goes to _regroupAfter.
        // The other checks ignore all four fields.
        var options = new ScanOptions
        {
            AudioLanguage = CurrentAudioLanguage(),
            ViaButton = viaButton,
            AudioCache = _audioCache,
            RegroupOnly = regroupOnly
        };

        // On a thread of its own, not on one of the pool's. A check blocks from its first request
        // to its last, and a sweep starts about thirty at once: Task.Run gave them every thread
        // the pool had, and then none was left for HttpClient to finish opening the connections
        // they were all waiting for. After the five seconds of the connect budget the server
        // counted as gone. Measured 2026-12-21 on .NET 11 with 16 cores: 23 of 29 checks failed
        // against a server that takes 80 connections in 32 ms; with room in the pool, none did.
        Task.Factory.StartNew(
                () => _session.Run(scanKey, state, options, shared),
                System.Threading.CancellationToken.None,
                TaskCreationOptions.LongRunning,
                TaskScheduler.Default)
            .ContinueWith(
                task => Dispatcher.InvokeAsync(() => FinishScan(scanKey, task)),
                TaskScheduler.Default);
    }

    private void FinishScan(string scanKey, Task<IReadOnlyList<IScanRow>> task)
    {
        _running.Remove(scanKey, out var state);

        // Cleared for EVERY tab of this scan and before anything else, because a failed scan
        // is still a finished one - the same reason the bookkeeping below no longer sits
        // behind an early return. A tint that only comes off on the success path would leave
        // a dead server's tabs amber for the rest of the session, which reads as "still
        // working" and is the opposite of what happened.
        foreach (var tab in TabRegistry.For(scanKey))
        {
            _pages[tab.Key].SetLoading(false);
        }

        // A failed scan is still a FINISHED scan, and the bookkeeping below has to run either
        // way. It used to sit behind an early return: the tab got its message and the method
        // left, skipping the buttons, the status line, and the "was that the last one?" test.
        //
        // Which made the end of a sweep depend on WHICH scan happened to finish last. If that
        // was a failed one, _running emptied without anyone noticing: no AllScansFinished, so
        // anything waiting on it waits forever; no WriteHistory, so _sweepStartedUtc stayed
        // set, so the next single-tab refresh saw a sweep still open and did not call
        // AllowRetry - and the tab would go on refusing to ask even after the server came back.
        //
        // Not reproduced, and said plainly rather than dressed up: with the server dead the
        // two disk-backed scans (layout, unassigned) take 5.0 and 5.5 s while every failing
        // one gives up on the 5 s connect budget or sooner, so a successful scan finishes last
        // and the sweep ends correctly. Measured 2026-08-24: AllScansFinished fired after
        // 11.9 s with every server scan failing. The defect is in the control flow, not in
        // today's timing, and a fix that waits for the timing to change is not a fix.
        //
        // WriteHistory on this path is safe, and that had to be checked before the return was
        // removed: it writes only pages with HasRun, and HasRun is set in Bind alone, which is
        // on the success path. A tab whose scan failed is therefore not recorded as zero - the
        // difference between "measured, nothing found" and "not measured" survives, which is
        // the whole point of that flag.
        if (task.IsCompletedSuccessfully && state?.NotMeasured is { } skipped)
        {
            // Unrun, not bound empty: "(0)" in the header and a zero in the history would both
            // say "measured, nothing found". MarkUnloaded clears a page that had rows and leaves
            // a never-run one alone, so the message is set either way.
            foreach (var tab in TabRegistry.For(scanKey))
            {
                _pages[tab.Key].MarkUnloaded(skipped.Shown);
                _pages[tab.Key].ShowMessage(skipped.Shown);
            }
        }
        else if (task.IsCompletedSuccessfully)
        {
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
                _pages[tab.Key].ShowWarning(FallbackWarning(state));
            }

            // The cure is offered when the FINDING calls for it, not when a scan happens to
            // have finished. Ghost rows are made by deleting things - through this tool,
            // through a context menu, through Explorer - and none of those runs a library
            // scan, so the banner that used to carry the button never appeared for the people
            // who needed it.
            if (rows.Any(r => r is Row { CacheOnly: true }))
            {
                OfferForget();
            }
        }
        else
        {
            var reason = task.Exception?.GetBaseException().Message ?? "unknown";
            Log.Err("scan '" + scanKey + "' failed: " + reason);
            foreach (var tab in TabRegistry.For(scanKey))
            {
                _pages[tab.Key].ShowMessage(reason);
            }
        }

        UpdateStatus();
        UpdateButtons();
        UpdateTitle();

        // Before the "was that the last one?" test, so a sweep does not count as finished while
        // the regroup it still owes is about to start.
        if (_regroupAfter.Remove(scanKey))
        {
            StartScan(scanKey, regroupOnly: true);
        }

        if (_running.Count == 0)
        {
            WriteHistory();
            AllScansFinished?.Invoke();
        }
    }

    /// <summary>
    /// Writes the window title: the tool, the server, and how much is still open.
    /// </summary>
    /// <remarks>
    /// <para>
    /// The count is the whole point of it. Whether an evening of tidying up actually helped is
    /// not answerable from fifteen tab headers - one falls, another rises, and nobody adds them
    /// up in their head. One number that has to go down is.
    /// </para>
    /// <para>
    /// Only tabs that HAVE RUN contribute, and when some have not the title says so rather than
    /// quietly leaving them out. A total that silently dropped the slow checks would read as
    /// progress the moment they were skipped - which is the same trap
    /// <see cref="TabPage.MarkUnloaded"/> exists to avoid, and it would be worse here, because
    /// a window title carries no "not measured" next to it.
    /// </para>
    /// <para>
    /// Nothing is appended before the first scan. A confident "0 findings" on an empty window
    /// is an answer to a question nobody has asked yet.
    /// </para>
    /// </remarks>
    private void UpdateTitle()
    {
        var head = AppInfo.Title + "  -  " + _session.Config.ServerUrl;

        var checks = 0;
        var ran = 0;
        var open = 0;
        foreach (var page in _pages.Values)
        {
            // The two log tabs are not checks: no scan behind them, nothing to count.
            if (page.Definition.ScanKey is null)
            {
                continue;
            }

            checks++;
            if (!page.HasRun)
            {
                continue;
            }

            ran++;
            open += page.OpenFindings;
        }

        Title = ran == 0
            ? head
            : head + "  -  " + (ran == checks
                ? Lang.T("TitleFindings", open)
                : Lang.T("TitleFindingsPartial", open, ran, checks));
    }

    /// <summary>
    /// Writes down how many findings each tab held, once per start.
    /// </summary>
    /// <remarks>
    /// <para>
    /// Only tabs that actually RAN are written. A tab behind a button nobody pressed has no
    /// number, and a 0 for it would be indistinguishable from a real zero in the graph - the
    /// difference between "measured, nothing found" and "not measured" has to survive, and a
    /// missing row is how it does.
    /// </para>
    /// <para>
    /// Failure is swallowed on purpose, and this is the one place in the tool where that is
    /// right: the history is a by-product. A locked file or a full disk must not stop the
    /// window from showing what it found. It is logged as a warning rather than silently, so
    /// "the graph stopped growing" is answerable.
    /// </para>
    /// <para>
    /// Two gates before anything is written, and they rule out different runs. A window that
    /// may not save its own state is the screenshot run - see <see cref="MaySaveState"/> -
    /// which sweeps the library for pictures, not to be counted. And a run hosted by another
    /// process is an acceptance probe: those load jf-lint.dll into pwsh, open a window, scan
    /// and close it, several in a minute. Their numbers are true and they are still not the
    /// library changing; in a graph they would outnumber the real starts.
    /// </para>
    /// <para>
    /// The host is checked structurally rather than with a flag each probe has to set: five
    /// of the eleven window probes do not set <see cref="MaySaveState"/> - probe-tabstrip
    /// deliberately does not, because the state file is what it tests - and every probe
    /// written later would have to remember. Measured 2026-08-24: the entry assembly is
    /// 'pwsh' under a probe and 'jf-lint' under the executable.
    /// </para>
    /// </remarks>
    private void WriteHistory()
    {
        if (_sweepStartedUtc is not { } started) { return; }

        var isFull = _sweepIsFull;
        _sweepStartedUtc = null;

        if (!MaySaveState) { return; }

        if (!ReferenceEquals(
            System.Reflection.Assembly.GetEntryAssembly(), typeof(MainWindow).Assembly))
        {
            return;
        }

        var ran = _pages
            .Where(p => p.Value.HasRun)
            .Select(p => new KeyValuePair<string, IReadOnlyList<IScanRow>>(p.Key, p.Value.Rows))
            .OrderBy(p => p.Key, StringComparer.Ordinal)
            .ToList();

        if (ran.Count == 0) { return; }

        try
        {
            var counts = RunSummary.Build(ran);
            var store = new HistoryStore(System.IO.Path.Combine(Paths.Root, HistoryStore.FileName));
            store.Record(
                _session.Config.ServerUrl,
                string.IsNullOrEmpty(_serverId) ? null : _serverId,
                _serverName,
                started,
                isFull,
                counts);
            Log.Info(
                "history: wrote " + counts.Count + " count(s) for " + ran.Count + " tab(s)"
                + (isFull ? string.Empty : " (one tab only)"));
        }
        catch (Exception ex)
        {
            Log.Warn("history not written: " + ex.Message);
        }
    }

    /// <summary>
    /// What to put above a tab whose scan had to take a slower route, if any.
    /// </summary>
    /// <param name="state">The finished scan's state.</param>
    /// <returns>The warning, or null when the fast route answered.</returns>
    /// <remarks>
    /// The console gets a line per fallback and this gets one line for the tab: repeating
    /// four of them above a grid would push the rows off the screen to say the same thing
    /// four times. The worse stage wins, since that is the one worth acting on.
    /// </remarks>
    private string? FallbackWarning(ScanState? state)
    {
        if (state is null || state.Fallbacks.Count == 0)
        {
            return null;
        }

        var worst = state.Fallbacks.OrderByDescending(f => f.Stage).First();
        return Lang.T(
            worst.Stage == 2 ? "TabUnknownWarnLib" : "TabUnknownWarnSlow",
            worst.Reason ?? "no answer");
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

            Toolbar_Main.Items.Add(BuildToolbarButton(button));
        }

        // The zoom first, then the view controls, in a tray of their own at the right edge.
        Toolbar_Right.Items.Add(_zoomLabel);
        foreach (var button in Toolbar.RightHandButtons)
        {
            Toolbar_Right.Items.Add(BuildToolbarButton(button));
        }
    }

    private Button BuildToolbarButton(ToolbarButton button)
    {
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

            var label = new TextBlock
            {
                Text = Lang.T(button.LabelKey),
                VerticalAlignment = VerticalAlignment.Center
            };

            var content = new StackPanel { Orientation = Orientation.Horizontal };
            content.Children.Add(glyph);
            content.Children.Add(label);

            // The same marching ants as the action buttons, in the colour that shows on a
            // pale toolbar. Measured before it was added: a focused toolbar button drew
            // nothing but a faint blue tint indistinguishable from hover, which is what made
            // the keyboard look like it had got stuck in a grid - it had merely moved up here.
            var control = new Button
            {
                Content = content,
                ToolTip = Lang.T(button.TipKey),
                Padding = new Thickness(8, 4, 8, 4),
                FocusVisualStyle = (Style)FindResource("Jf_Focus_OnLight"),
                Tag = button
            };
            control.Click += OnToolbarClick;

            _buttons[button.Key] = control;
            _buttonLabels[button.Key] = label;
            return control;
    }

    private TextBlock ZoomLabel => _zoomLabel;

    /// <summary>The audio language the check looks for: the tab's pick, else the config's.</summary>
    /// <returns>The setting as stored, or null. An empty pick is "none" and beats the config.</returns>
    private string? CurrentAudioLanguage()
        => _state.Text(AudioLanguageStateKey) ?? _session.Config.AudioLanguage;

    /// <summary>Builds the language picker of the audio-language tab.</summary>
    /// <param name="scanKey">The check a new pick regroups.</param>
    /// <returns>The picker.</returns>
    /// <remarks>
    /// "None" first, then the languages this Windows is set up for, a line, and every language
    /// .NET knows - all in the window's language, the ones at the top appearing in the full list
    /// as well, so nobody has to know that they were lifted out. A pick is stored at once and
    /// regroups the last fetch rather than asking again - over HTTP that fetch cost two minutes,
    /// and a language is a question asked of the same tracks.
    /// </remarks>
    private ComboBox BuildAudioLanguagePicker(string scanKey)
    {
        var none = new AudioLanguageChoice(string.Empty, Lang.T("TabAudioLangNone"));
        var all = AudioLanguages.All(Lang.Code);
        var windows = AudioLanguages.Windows();
        var top = all.Where(c => windows.Contains(c.Code, StringComparer.OrdinalIgnoreCase)).ToList();

        var choices = new List<AudioLanguageChoice> { none };
        choices.AddRange(top);
        if (top.Count > 0)
        {
            choices.Add(new AudioLanguageChoice(string.Empty, string.Empty) { IsSeparator = true });
        }

        choices.AddRange(all);

        // The first entry with the stored code, which is the one at the top when it is there.
        var current = AudioLanguages.Canonical(CurrentAudioLanguage()) ?? string.Empty;
        var picker = new ComboBox
        {
            Style = (Style)FindResource("Jf_ComboBox"),
            ItemContainerStyle = (Style)FindResource("Jf_LanguageItem"),
            ItemsSource = choices,
            DisplayMemberPath = nameof(AudioLanguageChoice.Label),
            MinWidth = 220,
            IsTextSearchEnabled = true,
            ToolTip = Lang.T("TabAudioLangPickTip"),
            SelectedItem = choices.FirstOrDefault(
                c => !c.IsSeparator && string.Equals(c.Code, current, StringComparison.OrdinalIgnoreCase)) ?? none
        };

        // Typing "Deu" finds Deutsch: by the name, not by the label with its code on the end.
        TextSearch.SetTextPath(picker, nameof(AudioLanguageChoice.Name));

        // Attached after the first selection is set, or building the window would count as a pick.
        picker.SelectionChanged += (_, _) =>
        {
            // The line is disabled and cannot be picked; the test only keeps it from ever being
            // read as "none" should that change.
            if (picker.SelectedItem is not AudioLanguageChoice choice || choice.IsSeparator)
            {
                return;
            }

            _state.Set(AudioLanguageStateKey, choice.Code);
            if (_running.ContainsKey(scanKey))
            {
                _regroupAfter.Add(scanKey);
                return;
            }

            StartScan(scanKey, regroupOnly: true);
        };

        return picker;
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
            Margin = new Thickness(8, 6, 8, 2),
            Foreground = Brushes.DimGray
        };

        // Says that this tab was filled the slow way, and why. Beside the message block
        // rather than in it: that one HIDES the grid, which is right for "loading" and wrong
        // for a warning that has to stand next to the rows it applies to.
        var warning = new TextBlock
        {
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(8, 2, 8, 2),
            Foreground = new SolidColorBrush(Color.FromRgb(0xCC, 0x7A, 0x00)),
            FontWeight = FontWeights.Bold,
            Visibility = Visibility.Collapsed
        };

        var filter = new TextBox
        {
            Style = (Style)FindResource("Search_Box"),
            Margin = new Thickness(8, 2, 8, 6)
        };

        var layout = new DockPanel();
        DockPanel.SetDock(hint, Dock.Top);
        DockPanel.SetDock(warning, Dock.Top);
        DockPanel.SetDock(message, Dock.Top);
        layout.Children.Add(hint);
        layout.Children.Add(warning);

        // The two expensive checks start here rather than with everything else. The button
        // is in the tab and not only on the toolbar because an empty tab has to say how it
        // gets filled - "Refresh this tab" is the same thing and nobody would look for it.
        if (tab.ScanButtonKey is { } buttonKey)
        {
            var start = new Button
            {
                Content = Lang.T(buttonKey),
                ToolTip = Lang.T(buttonKey + "Tip"),
                Style = (Style)FindResource("Jf_Action_Mark"),
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(8, 2, 8, 6)
            };
            start.Click += (_, _) =>
            {
                if (tab.ScanNoticeKey is { } noticeKey)
                {
                    Status_Text.Text = Lang.T(noticeKey);
                }

                StartScan(tab.ScanKey!, viaButton: true);
            };

            // The picker goes in one row with the button, because the two answer one question
            // together: which language, and how hard to ask.
            UIElement bar = start;
            if (tab.AudioLanguagePicker)
            {
                start.Margin = new Thickness(8, 0, 0, 0);
                var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(8, 2, 8, 6) };
                row.Children.Add(new TextBlock
                {
                    Text = Lang.T("TabAudioLangPick"),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 6, 0)
                });
                row.Children.Add(BuildAudioLanguagePicker(tab.ScanKey!));
                row.Children.Add(start);
                bar = row;
            }

            DockPanel.SetDock(bar, Dock.Top);
            layout.Children.Add(bar);
        }

        // A box of its own only for the two log tabs. The findings tabs are covered by the
        // global search above the tab strip, and leaving a second box on each of them would
        // be two places to type and two answers to reconcile. The TextBox is still built for
        // them because it is what the filter reads from - it is simply never shown, and the
        // needle for those tabs comes from the global one.
        // The two log tabs, named once and read twice: they get their own filter box, and
        // their rows are log lines rather than findings, which decides the row menu below.
        // The server log has a ScanKey like any findings tab, so that is not the test.
        var isLog = tab.Key is "AppLog" or "Log";
        if (isLog)
        {
            DockPanel.SetDock(filter, Dock.Top);
            layout.Children.Add(filter);
        }

        layout.Children.Add(message);

        var okPane = tab.OkColumns is null ? null : BuildOkPane(tab);
        layout.Children.Add(okPane is null ? grid : SplitWith(grid, okPane, tab.Key));

        var item = new TabItem { Content = layout };
        Tabs_Main.Items.Add(item);

        // Columns and the key handler for EVERY tab, the app log included. Its columns used
        // to be built by a method of their own, which is how they ended up missing from the
        // table the filter reads - and its grid had no key handler, so Tab was trapped there
        // as well.
        foreach (var column in tab.Columns)
        {
            grid.Columns.Add(BuildColumn(column, tab.Monospace));
        }

        grid.PreviewKeyDown += OnGridPreviewKeyDown;
        grid.GotKeyboardFocus += OnGridGotFocus;

        // Every tab, grouped or not - the handler returns straight away for an ungrouped one.
        grid.Sorting += OnGridSorting;

        // Both of these for EVERY tab, the two log tabs included. Copying rows is the one
        // action that means something on all of them, and the app log had no menu at all -
        // Ctrl+C worked there from the start and there was no way to find that out. The
        // right-button handler has to come with it: without it the menu opens on the row
        // under the cursor and copies the one that was selected before.
        grid.ContextMenu = BuildRowMenu(grid, findings: !isLog);
        grid.PreviewMouseRightButtonDown += OnGridRightButtonDown;

        TabPage page;
        if (tab.ScanKey is null)
        {
            _appLogHeader = new TextBlock();
            _appLogTab = item;
            item.Header = _appLogHeader;
            // No group styles: the app log is the one tab that is not grouped at all.
            page = new TabPage(
                tab, Lang.T(tab.HeaderKey), item, grid, message, warning, filter, () => IsRegexOn(filter), null, null);

            // Through the page rather than straight onto the grid, so the page has a view to
            // filter. Without one its box did nothing at all.
            page.BindLive(_appLog);
            UpdateAppLogHeader();
        }
        else
        {
            grid.MouseDoubleClick += OnRowDoubleClick;
            grid.SelectionChanged += (_, _) => UpdateButtons();
            item.Header = Lang.T(tab.HeaderKey);
            page = new TabPage(
                // The mode of the box this tab actually reads from: its own when it has one,
                // the global box otherwise - the same box its needle comes from.
                tab, Lang.T(tab.HeaderKey), item, grid, message, warning, filter,
                () => IsRegexOn(isLog ? filter : Search_Global),
                (GroupStyle)FindResource("Group_Findings"),
                (GroupStyle)FindResource("Group_Findings_Sub"),
                okPane);

            if (okPane is not null)
            {
                okPane.MarkButton.Click += (_, _) => MarkOk(page);
                okPane.UndoButton.Click += (_, _) => UndoOk(page);
            }
        }

        if (isLog)
        {
            WireSearchBox(filter, "SearchTab", "SearchTabTip", tab.Key);
            filter.TextChanged += (_, _) => page.ApplyFilterAndCount();
        }
        return page;
    }

    /// <summary>
    /// The "checked, this is fine" list that sits under the name-vs-folder grid.
    /// </summary>
    /// <param name="tab">The tab it belongs to.</param>
    /// <returns>The second grid, its buttons and its reason box.</returns>
    /// <remarks>
    /// It gets the same treatment as any findings grid - context menu, right-click selects,
    /// Ctrl+D, double-click - because it holds the same rows. Wiring it separately is how the
    /// PowerShell version ended up with grids that had a menu entry doing nothing.
    /// </remarks>
    private OkPane BuildOkPane(TabDefinition tab)
    {
        var grid = new DataGrid
        {
            Style = (Style)FindResource("Grid_Ok"),
            Name = "Grid_" + tab.Key + "_Ok"
        };
        foreach (var column in tab.OkColumns ?? [])
        {
            grid.Columns.Add(BuildColumn(column, tab.Monospace));
        }

        grid.MouseDoubleClick += OnRowDoubleClick;
        grid.SelectionChanged += (_, _) => UpdateButtons();
        // findings: it holds findings rows, so it gets every entry - the copy one included,
        // which it never had either.
        grid.ContextMenu = BuildRowMenu(grid, findings: true);
        grid.PreviewMouseRightButtonDown += OnGridRightButtonDown;
        grid.PreviewKeyDown += OnGridPreviewKeyDown;
        grid.GotKeyboardFocus += OnGridGotFocus;

        // TabIndex rather than child order: the DockPanel has to add the docked buttons before
        // the box that fills what is left, but the keyboard should go mark -> reason -> back,
        // which is the order the work happens in. The bar navigates locally so these three
        // numbers are read.
        // Which list this tab files into - now an entry in the registry, which is what the
        // comment that stood here promised when there were two of them. The third one made the
        // old expression actively dangerous rather than merely untidy: its ELSE branch was the
        // mismatch list, so a new tab with OkColumns and no arm of its own would have written
        // its decisions into another tab's file, silently and in the right format.
        var okList = (tab.OkListFactory ?? throw new InvalidOperationException(
            $"tab '{tab.Key}' has OkColumns but no OkListFactory"))();
        var texts = tab.OkTexts ?? throw new InvalidOperationException(
            $"tab '{tab.Key}' has OkColumns but no OkTexts");

        var mark = new Button
        {
            Content = Lang.T(texts.MarkOkKey),
            ToolTip = Lang.T(texts.MarkOkTipKey),
            Style = (Style)FindResource("Jf_Action_Mark"),
            Margin = new Thickness(0, 0, 8, 0),
            TabIndex = 1
        };
        var undo = new Button
        {
            Content = Lang.T(texts.UndoKey),
            ToolTip = Lang.T(texts.UndoTipKey),
            Style = (Style)FindResource("Jf_Action_Undo"),
            Margin = new Thickness(8, 0, 0, 0),
            TabIndex = 3
        };
        var label = new TextBlock
        {
            Text = Lang.T(texts.LabelKey) + " (0)",
            FontWeight = FontWeights.Bold,
            VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(8, 0, 0, 0)
        };
        // The same shell as the search boxes, without their parts: this one is written into,
        // not searched with. Its cue text says which, so the two cannot be confused - they
        // were, and reasonably: it was the last square box on the window.
        // The label goes INSIDE as cue text, the way the search boxes carry theirs - the same
        // string in both places read as a stutter, "Reason: [Reason:]". The trailing colon is
        // dropped rather than a second language key added: it belongs to a label standing
        // beside something, not to a hint sitting inside it.
        var reason = new TextBox
        {
            Style = (Style)FindResource("Plain_Box"),
            Tag = Lang.T(texts.ReasonLabelKey).TrimEnd(':', ' '),
            ToolTip = Lang.T(texts.ReasonTipKey),
            TabIndex = 2
        };

        var bar = new DockPanel { Margin = new Thickness(0, 6, 0, 4) };
        KeyboardNavigation.SetTabNavigation(bar, KeyboardNavigationMode.Local);
        DockPanel.SetDock(mark, Dock.Left);
        DockPanel.SetDock(undo, Dock.Right);
        DockPanel.SetDock(label, Dock.Right);
        bar.Children.Add(mark);
        bar.Children.Add(undo);
        bar.Children.Add(label);

        // Last and undocked, so the box takes whatever width is left over.
        bar.Children.Add(reason);

        var lower = new DockPanel();
        DockPanel.SetDock(bar, Dock.Top);
        lower.Children.Add(bar);
        lower.Children.Add(grid);

        return new OkPane(grid, lower, mark, undo, label, reason, okList)
        {
            LabelText = Lang.T(texts.LabelKey),
            MissingLabel = Lang.T("Missing"),
            EmptyRow = tab.OkEmptyRow is { } empty ? () => empty(Lang) : null
        };
    }

    /// <summary>
    /// Puts the two lists one above the other with a draggable divider.
    /// </summary>
    /// <param name="upper">The findings grid.</param>
    /// <param name="pane">The lower list.</param>
    /// <param name="tabKey">Which tab, for remembering the ratio.</param>
    /// <returns>The layout.</returns>
    /// <remarks>
    /// Star heights rather than pixels, so the two share whatever the window has and the
    /// ratio survives a resize. It is restored from the state file under the same keys the
    /// PowerShell tool uses, because both write that file and a divider that jumps when the
    /// other tool was opened last would be its own small bug.
    /// </remarks>
    private System.Windows.Controls.Grid SplitWith(DataGrid upper, OkPane pane, string tabKey)
    {
        var top = _state.Number("Split_" + tabKey + "_Top") ?? 3;
        var bottom = _state.Number("Split_" + tabKey + "_Bottom") ?? 2;

        var split = new System.Windows.Controls.Grid();
        split.RowDefinitions.Add(new RowDefinition { Height = new GridLength(top, GridUnitType.Star) });
        split.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        split.RowDefinitions.Add(new RowDefinition { Height = new GridLength(bottom, GridUnitType.Star) });

        var splitter = new GridSplitter
        {
            Height = 5,
            HorizontalAlignment = HorizontalAlignment.Stretch,
            VerticalAlignment = VerticalAlignment.Center,
            ResizeBehavior = GridResizeBehavior.PreviousAndNext,
            ResizeDirection = GridResizeDirection.Rows,
            Background = new SolidColorBrush(Color.FromRgb(0xD0, 0xD0, 0xD0)),
            ToolTip = Lang.T("TabMismatchSplitterTip")
        };

        System.Windows.Controls.Grid.SetRow(upper, 0);
        System.Windows.Controls.Grid.SetRow(splitter, 1);
        System.Windows.Controls.Grid.SetRow(pane.Layout, 2);
        split.Children.Add(upper);
        split.Children.Add(splitter);
        split.Children.Add(pane.Layout);

        pane.Rows = split.RowDefinitions;
        return split;
    }

    private DataGridTextColumn BuildColumn(ColumnSpec spec, bool monospace)
    {
        // A path column keeps its END when it does not fit - cut off on the left, see the style,
        // and faded in where it is cut, see PathColumn; everything else keeps its start and ends
        // in "…".
        var column = spec.HeadTrim ? new PathColumn() : new DataGridTextColumn();
        column.Header = Lang.T(spec.HeaderKey);
        column.Binding = new Binding(spec.Binding);
        column.Width = spec.Width;
        column.MinWidth = 40;

        column.ElementStyle = (Style)FindResource((spec.HeadTrim, monospace) switch
        {
            (true, true) => "Text_Mono_ClipLeft",
            (true, false) => "Text_ClipLeft",
            (false, true) => "Text_Mono",
            (false, false) => "Text_Ellipsis"
        });

        // The finding column is sorted by SortKey rather than by its own text: the text is
        // written for a reader, the key carries the order the scan meant.
        column.SortMemberPath =
            spec.Binding == nameof(Row.Finding) ? nameof(Row.SortKey) : spec.Binding;

        return column;
    }

    /// <summary>
    /// Hands the global needle to every findings tab.
    /// </summary>
    /// <remarks>
    /// Counting for all of them, rebuilding for one. The counts are what the tab headers
    /// show, and they are cheap; rebuilding a grouped view is not, so the tabs nobody is
    /// looking at are marked stale and catch up when they are selected.
    /// </remarks>
    private void ApplyGlobalSearch()
    {
        var needle = Search_Global.Text.Trim();

        // A pattern that is only half typed must LOOK half typed. Left to run it would filter
        // every tab down to nothing, and a fifth of a second after the opening bracket every
        // header would read (0/9683) - which is an answer, not a question in progress.
        if (!SearchQuery.TryParse(needle, IsRegexOn(Search_Global), out var query, out var error))
        {
            SearchBox.SetIsInvalid(Search_Global, true);
            Status_Text.Text = Lang.T("StBadPattern", error ?? string.Empty);
            return;
        }

        SearchBox.SetIsInvalid(Search_Global, false);
        var watch = System.Diagnostics.Stopwatch.StartNew();

        foreach (var page in _pages.Values)
        {
            if (page.TakesGlobalSearch)
            {
                page.SetNeedle(needle, query);
            }
        }

        CurrentPage()?.EnsureFiltered();
        watch.Stop();

        Status_Text.Text = needle.Length == 0
            ? Lang.T("StReady")
            : Lang.T("StSearched", needle, Matches(), watch.Elapsed.TotalMilliseconds);
    }

    private int Matches()
        => _pages.Values.Where(p => p.TakesGlobalSearch).Sum(p => p.MatchCount);

    // ---- the row menu -----------------------------------------------------------------

    /// <summary>
    /// The right-click menu for one grid, built from <see cref="RowMenu.Entries"/>.
    /// </summary>
    /// <param name="grid">The grid it belongs to, as the copy command's target.</param>
    /// <param name="findings">
    /// False for the two log tabs, which only get the entries that can act on a log row.
    /// </param>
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
    /// <para>
    /// <b>That same popup is why the copy entry needs an explicit
    /// <see cref="MenuItem.CommandTarget"/>.</b> A routed command with no target goes to the
    /// keyboard-focused element, and while a context menu is open that is not the grid - so
    /// the entry would be greyed out or copy from somewhere else entirely.
    /// </para>
    /// </remarks>
    private ContextMenu BuildRowMenu(DataGrid grid, bool findings)
    {
        var menu = new ContextMenu { LayoutTransform = _zoom };
        foreach (var entry in RowMenu.Entries)
        {
            if (entry is null)
            {
                // Filtering entries out would otherwise leave a separator at the top or two
                // in a row, so one is only added after something it can separate.
                if (menu.Items.Count > 0 && menu.Items[menu.Items.Count - 1] is not Separator)
                {
                    menu.Items.Add(new Separator());
                }

                continue;
            }

            if (entry.FindingsOnly && !findings)
            {
                continue;
            }

            var item = new MenuItem
            {
                Header = Lang.T(entry.LabelKey),
                InputGestureText = entry.GestureKey is null ? string.Empty : Lang.T(entry.GestureKey),
                Tag = entry
            };

            if (entry.Key == "CopyRows")
            {
                // The command itself, not a handler of our own: the entry then IS Ctrl+C,
                // including which rows and columns it takes and the ClipboardCopyMode the
                // grid style sets. A second implementation would be a second thing to keep
                // in step with the first.
                item.Command = ApplicationCommands.Copy;
                item.CommandTarget = grid;
            }
            else
            {
                item.Click += OnRowMenuClick;
            }

            menu.Items.Add(item);
        }

        while (menu.Items.Count > 0 && menu.Items[menu.Items.Count - 1] is Separator)
        {
            menu.Items.RemoveAt(menu.Items.Count - 1);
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
            // An entry backed by a command keeps its own enabled state - CanExecute already
            // answers "is there a selection to copy". Assigning IsEnabled here would pin it
            // to whatever it was at that moment and break the coupling for good.
            if (item.Command is not null)
            {
                continue;
            }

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
    /// <summary>
    /// Puts the focus on the row worth looking at when the keyboard arrives in a grid.
    /// </summary>
    /// <param name="sender">The grid.</param>
    /// <param name="e">Where the focus came from.</param>
    /// <remarks>
    /// <para>
    /// A DataGrid focuses its CURRENT CELL, and that starts at the first row and stays there,
    /// which produced both halves of the complaint: tabbing in put a black focus rectangle on
    /// row one while nothing was selected, and tabbing back in after picking row four landed
    /// on row one again.
    /// </para>
    /// <para>
    /// It has to happen AFTER the focus lands, which is why this is GotKeyboardFocus and not
    /// its preview. Setting the current cell in the preview was the first attempt and it
    /// measured as doing nothing: the focus was on its way to a particular cell, and arriving
    /// there set the current cell back. So the cell is focused outright instead, and the
    /// second pass through here returns at the guard below.
    /// </para>
    /// <para>
    /// An existing selection is left exactly as it is, several rows included; only an empty
    /// one is filled, because a focused list with nothing picked is a list whose toolbar can
    /// do nothing.
    /// </para>
    /// </remarks>
    private void OnGridGotFocus(object sender, KeyboardFocusChangedEventArgs e)
    {
        if (sender is not DataGrid grid || grid.Items.Count == 0)
        {
            return;
        }

        // Only when the focus comes from OUTSIDE. Moving from cell to cell inside the grid
        // raises this too, and correcting that would fight the arrow keys.
        if (e.OldFocus is DependencyObject old && IsInside(old, grid))
        {
            return;
        }

        var target = grid.SelectedItems.Count > 0
            ? grid.SelectedItems[0]
            : grid.Items.Cast<object>().FirstOrDefault(r => r is not IScanRow { IsPlaceholder: true });
        if (target is null)
        {
            return;
        }

        if (grid.SelectedItems.Count == 0)
        {
            grid.SelectedItem = target;
        }

        grid.ScrollIntoView(target);
        grid.UpdateLayout();

        // The container exists only once the row is realized, which the scroll above sees to.
        if (grid.ItemContainerGenerator.ContainerFromItem(target) is DataGridRow row
            && FirstCell(row) is { } cell)
        {
            cell.Focus();
        }
    }

    /// <summary>
    /// Stops a clicked cell from dragging the table sideways.
    /// </summary>
    /// <param name="sender">The cell.</param>
    /// <param name="e">The request to scroll it into view.</param>
    /// <remarks>
    /// <para>
    /// A clicked cell takes the keyboard focus, focus raises <c>RequestBringIntoView</c>, and
    /// the <see cref="System.Windows.Controls.ScrollViewer"/> scrolls until the cell shows
    /// whole. On the wide path column that means a jump to the right for a click that was
    /// only meant to pick the row.
    /// </para>
    /// <para>
    /// Suppressed only while a mouse button is down. The keyboard raises the same event, and
    /// there it is wanted: arrowing onto a cell past the right edge should take you there.
    /// The button is still down when the cell takes focus - <c>DataGridCell</c> does that in
    /// its mouse-DOWN handler - so the state of the button separates the two cases without
    /// keeping a flag that would have to be reset.
    /// </para>
    /// </remarks>
    private void OnCellRequestBringIntoView(object sender, RequestBringIntoViewEventArgs e)
    {
        if (Mouse.LeftButton == MouseButtonState.Pressed
            || Mouse.RightButton == MouseButtonState.Pressed)
        {
            e.Handled = true;
        }
    }

    /// <summary>
    /// Sorts inside the groups instead of re-ordering the groups.
    /// </summary>
    /// <param name="sender">The table whose header was clicked.</param>
    /// <param name="e">The column it belongs to.</param>
    /// <remarks>
    /// <para>
    /// A grouped view puts its groups in whatever order the sort produces, so by default
    /// clicking a column header moved the second group above the first - the harmless folders
    /// above the ones Jellyfin got wrong, warnings above errors. Those groups are not
    /// interchangeable: the first one is the one that needs doing.
    /// </para>
    /// <para>
    /// The sort itself is in <see cref="GridSort"/>, so that it can be exercised without a
    /// window: a grid, a handful of rows and an assertion about the order.
    /// </para>
    /// <para>
    /// Wired in code rather than through the shared style: <c>DataGrid.Sorting</c> is an
    /// ordinary CLR event, not a routed one, so an <c>EventSetter</c> cannot carry it.
    /// </para>
    /// </remarks>
    private void OnGridSorting(object sender, DataGridSortingEventArgs e)
    {
        if (sender is DataGrid grid && GridSort.Apply(grid, e.Column) is not null)
        {
            e.Handled = true;
        }
    }

    /// <summary>The first cell of a row, which is what carries the focus rectangle.</summary>
    /// <param name="node">The row, or anything below it.</param>
    /// <returns>The cell, or null before the row is realized.</returns>
    private static DataGridCell? FirstCell(DependencyObject node)
    {
        if (node is DataGridCell found)
        {
            return found;
        }

        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(node); i++)
        {
            if (FirstCell(VisualTreeHelper.GetChild(node, i)) is { } cell)
            {
                return cell;
            }
        }

        return null;
    }

    /// <summary>Whether an element sits inside a given one.</summary>
    /// <param name="node">The element to test.</param>
    /// <param name="ancestor">The container.</param>
    /// <returns>True when <paramref name="node"/> is <paramref name="ancestor"/> or below it.</returns>
    private static bool IsInside(DependencyObject? node, DependencyObject ancestor)
    {
        for (; node is not null; node = VisualTreeHelper.GetParent(node))
        {
            if (ReferenceEquals(node, ancestor))
            {
                return true;
            }
        }

        return false;
    }

    private void OnGridPreviewKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.D && Keyboard.Modifiers == ModifierKeys.Control)
        {
            CopyDiagnosis();
            e.Handled = true;
            return;
        }

        // Home and End mean the top and the bottom of the LIST. A DataGrid reads them as the
        // first and last cell of the current row, which in a read-only grid moves sideways
        // and stays on the row it started from - the same mismatch as Tab below, and the same
        // reason: there is nothing inside a row to walk along.
        if (sender is DataGrid keyed
            && GridKeys.JumpTarget(e.Key, Keyboard.Modifiers, keyed.Items.Count) is { } index)
        {
            var target = keyed.Items[index];
            keyed.SelectedItem = target;
            keyed.ScrollIntoView(target);
            keyed.UpdateLayout();

            // The row container exists only once the row is realized, which the scroll sees
            // to. Without moving the focus as well, the next arrow key carries on from the
            // row the caret was on before the jump.
            if (keyed.ItemContainerGenerator.ContainerFromItem(target) is DependencyObject row
                && FirstCell(row) is { } cell)
            {
                cell.Focus();
            }

            e.Handled = true;
            return;
        }

        // A DataGrid takes Tab for itself and walks from cell to cell with it, so tabbing
        // through the window stopped dead in the first grid and went down the rows instead.
        // These grids are read-only lists - there is nothing inside a cell to reach - so Tab
        // means what it means everywhere else in the window: the next control.
        //
        // PLAIN Tab only. Ctrl+Tab belongs to the tab strip and is handled at the window,
        // which sees the key first - this claimed it as well at first, and switching tabs
        // from a grid stopped working the moment the grids stopped swallowing Tab.
        if (e.Key == Key.Tab
            && (Keyboard.Modifiers & ModifierKeys.Control) == 0
            && sender is DataGrid grid)
        {
            var direction = (Keyboard.Modifiers & ModifierKeys.Shift) != 0
                ? FocusNavigationDirection.Previous
                : FocusNavigationDirection.Next;
            grid.MoveFocus(new TraversalRequest(direction));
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
        var tabLine = CurrentPage() is { } page ? Diagnosis.TabLine([page.Definition], Lang) : null;

        Cursor = Cursors.Wait;
        Task.Run(() => Diagnosis.Build(rows, context, tabLine))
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

    // ---- the "checked, this is fine" list ----------------------------------------------

    /// <summary>
    /// Moves the picked rows down into the OK list and writes the decision out.
    /// </summary>
    /// <param name="page">The tab.</param>
    private void MarkOk(TabPage page)
    {
        if (page.Ok is not { } pane)
        {
            return;
        }

        // Explicitly from the UPPER grid, not from whichever has the selection: this button
        // only ever means "take these hits out of the list to work through".
        var rows = page.PendingSelection;
        if (rows.Count == 0)
        {
            Status_Text.Text = Lang.T("StSelectRowUpper");
            return;
        }

        var marked = pane.List.Mark(rows, pane.Reason.Text.Trim());
        if (SaveOkList(pane))
        {
            pane.Reason.Text = string.Empty;
            page.Rebind();
            UpdateTitle();
            Status_Text.Text = Lang.T("StMarkedOk", marked);
        }
    }

    /// <summary>Takes the picked decisions back.</summary>
    /// <param name="page">The tab.</param>
    private void UndoOk(TabPage page)
    {
        if (page.Ok is not { } pane)
        {
            return;
        }

        var rows = pane.Grid.SelectedItems.Cast<object>().ToList();
        if (rows.Count == 0)
        {
            Status_Text.Text = Lang.T("StSelectRowLower");
            return;
        }

        // Asked first, and by NAME. Taking a decision back throws away a reason somebody
        // typed and a date - small, but not regenerable - and the two buttons sit next to
        // each other, so a slip is one click. Cancel is the default answer for the same
        // reason: a stray Return must undo nothing.
        //
        // EVERY name, not the first twelve. The cap dates from when the names were joined into
        // one string for a message box; the dialog has a scrolling list now that grows with
        // its window, so the cap only left room empty and hid what was about to be thrown
        // away - 71 of 83 on the day it was noticed.
        var names = rows.Select(DescribeForUndo).ToList();

        if (!Confirm(Lang.T("AskUndoOkTitle"), Lang.T("AskUndoOk", rows.Count), names))
        {
            Status_Text.Text = Lang.T("StUndoCancelled");
            return;
        }

        var removed = pane.List.Unmark(rows);
        if (SaveOkList(pane))
        {
            page.Rebind();
            UpdateTitle();
            Status_Text.Text = Lang.T("StMovedBack", removed);
        }
    }

    /// <summary>Names a row in the confirmation before its decision is taken back.</summary>
    /// <param name="row">The row.</param>
    /// <returns>Enough of it to recognise, in one line.</returns>
    /// <remarks>
    /// By NAME rather than by count, because taking a decision back throws away a reason
    /// somebody typed and a date - small, but not regenerable - and the two buttons sit beside
    /// each other. What identifies a row differs per tab, which is why this switches rather
    /// than reading one property: a mismatch row is a folder, a mixed-quality row is a series.
    /// </remarks>
    private static string DescribeForUndo(object row) => row switch
    {
        MismatchRow m => m.JellyfinName + "  -  " + m.Folder,
        Row r => r.Series + "  -  " + r.Finding,
        _ => row.ToString() ?? string.Empty
    };

    /// <summary>Writes the list and says so if it could not be written.</summary>
    /// <param name="pane">The pane holding it.</param>
    /// <returns>True when it was saved.</returns>
    /// <remarks>
    /// The rebind is skipped when the save failed, so what is on screen still matches what is
    /// on disk. Showing the row moved and finding it back tomorrow is worse than not moving it.
    /// </remarks>
    private bool SaveOkList(OkPane pane)
    {
        if (pane.List.Save() is not { } problem)
        {
            return true;
        }

        Status_Text.Text = Lang.T("StOkListSaveFailed", problem);
        Log.Err("could not save the \"checked & OK\" list: " + problem);
        return false;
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
                // Asked of the term the button will really search, not of the name it used to
                // take: a row can have a path and no series name, and then the button works.
                "EverythingSeries" => actionable && everything && RowFacts.SeriesSearchTerm(row) is not null,
                "EverythingSeason" => actionable && everything && RowFacts.SeasonName(row) is not null,
                "Remove" => _canRemove && Removal.Collect(SelectedRows()).Count > 0,
                "LoadSlow" => PendingSlowScans().Count > 0,
                _ => !button.NeedsRow || actionable
            };
        }
    }

    /// <summary>
    /// The slow checks that have not run and are not running.
    /// </summary>
    /// <returns>Their scan keys, each once.</returns>
    /// <remarks>
    /// <para>
    /// Asked rather than remembered, so the button needs no state of its own and cannot drift
    /// out of step with what actually happened. It answers "nothing outstanding" by itself in
    /// every case that matters: on a normal start the slow checks are already running, so they
    /// are in <c>_running</c>; once they finish their pages have <c>HasRun</c>; and only a run
    /// started with <c>--skip-slow-tabs</c> leaves them in neither, which is exactly when the
    /// button should be pressable.
    /// </para>
    /// <para>
    /// A check that FAILED lands back in neither as well, since <c>HasRun</c> is set in
    /// <c>Bind</c> alone. That re-enables the button, and it should: after a server comes back
    /// the four expensive ones are the ones worth another try, and nothing else offers that
    /// without re-running everything.
    /// </para>
    /// </remarks>
    private List<string> PendingSlowScans() => TabRegistry.All
        .Where(t => t.Slow && t.ScanKey is not null && !t.OnDemand)
        .Where(t => !_running.ContainsKey(t.ScanKey!))
        .Where(t => _pages.TryGetValue(t.Key, out var page) && !page.HasRun)
        .Select(t => t.ScanKey!)
        .Distinct(StringComparer.OrdinalIgnoreCase)
        .ToList();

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

            case "LoadSlow":
                foreach (var slow in PendingSlowScans()) { StartScan(slow); }
                UpdateButtons();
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
                // Trimmed to the series: the whole release name finds the one folder it came
                // from, which is the folder already on screen.
                Everything(RowFacts.SeriesSearchTerm(row));
                break;

            case "EverythingSeason":
                EverythingSeason(row);
                break;

            case "Remove":
                RemoveSelected();
                break;

            case "Restart":
                RestartServer();
                break;

            case "TabStrip":
                SetTabStrip(Tabs_Main.TabStripPlacement != Dock.Left);
                break;
        }
    }

    /// <summary>
    /// Puts the tab strip along the side or back across the top.
    /// </summary>
    /// <param name="left">True for the side.</param>
    /// <remarks>
    /// <para>
    /// Fifteen tabs do not fit across the top at any zoom above about 120 %, so they wrap and
    /// the strip eats a second row of height. Down the side they cannot wrap at all: measured
    /// at 140 %, the fifteen take 419 px of the 1,149 available, which leaves room for a good
    /// many more. It costs 236 px of width, which is the trade.
    /// </para>
    /// <para>
    /// Safe to flip while running - measured rather than assumed, because the rows are bound,
    /// the columns carry restored widths and one tab has a second grid and a splitter. After a
    /// flip and a flip back: same rows, same widths, and the context menus still hold the
    /// window's own zoom transform rather than a fresh copy.
    /// </para>
    /// </remarks>
    private void SetTabStrip(bool left)
    {
        Tabs_Main.TabStripPlacement = left ? Dock.Left : Dock.Top;
        if (_buttons.TryGetValue("TabStrip", out var button))
        {
            button.ToolTip = Lang.T(left ? "ToolbarTabStripTipTop" : "ToolbarTabStripTip");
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
        var picked = Removal.Collect(SelectedRows());
        if (picked.Count == 0)
        {
            Status_Text.Text = Lang.T("RemoveNothingSelected");
            return;
        }

        // What the scan saw is not what is there now: a stale series keeps its seasons and the
        // virtual episodes the fetcher makes, and none of those are in the rows. Asking the
        // server first is what makes the confirmation honest - it lists what will actually go.
        // Off the UI thread, because it is a handful of round trips.
        Status_Text.Text = Lang.T("StRemoveExpanding");
        Task.Run(() => Removal.Expand(_session.Client, picked))
            .ContinueWith(
                t => Dispatcher.InvokeAsync(() => RemoveConfirmed(
                    t.IsCompletedSuccessfully ? t.Result : picked)),
                TaskScheduler.Default);
    }

    /// <summary>
    /// Asks whether Jellyfin is scanning its library and shows the banner accordingly.
    /// </summary>
    /// <remarks>
    /// Quiet on failure, like the session poll: an unreachable server is already obvious
    /// from everything else in the window, and an error about a banner nobody asked for
    /// would bury the one that matters.
    /// </remarks>
    private void PollLibraryScan()
        => Task.Run(() => ServerControl.LibraryScan(_session.Client))
            .ContinueWith(
                t =>
                {
                    if (t.IsCompletedSuccessfully)
                    {
                        Dispatcher.InvokeAsync(() => ShowLibraryScan(t.Result));
                    }
                },
                TaskScheduler.Default);

    /// <summary>
    /// Puts the library-scan warning up or takes it down, and offers the cache clear once
    /// a scan has finished.
    /// </summary>
    /// <param name="status">What the server said.</param>
    /// <remarks>
    /// The offer appears on the EDGE from running to idle, not while a scan runs and not at
    /// startup: a scan removes rows through Jellyfin's own path, which leaves them in its
    /// in-memory folder tree, so the moment one ends is the moment the tool may start
    /// listing entries the database no longer has. Measured by the other side on a real
    /// scan: 70 stranded rows, cleared by one call.
    /// </remarks>
    private void ShowLibraryScan(ServerControl.ScanStatus status)
    {
        if (status.Running)
        {
            Warn_Scan.Text = status.Percent >= 0
                ? Lang.T("WarnScanPercent", status.Percent)
                : Lang.T("WarnScan");
            Btn_Forget.Visibility = Visibility.Collapsed;
            Warn_Bar.Visibility = Visibility.Visible;
            _scanWasRunning = true;
            _forgetOffered = false;
            return;
        }

        if (!_scanWasRunning)
        {
            // The offer STAYS until it is used. It first vanished on the very next poll
            // five seconds later, which is long enough to see it and not long enough to
            // reach it - and the thing it offers is the whole reason the banner exists.
            if (!_forgetOffered)
            {
                Warn_Bar.Visibility = Visibility.Collapsed;
            }

            return;
        }

        _scanWasRunning = false;
        _forgetOffered = true;
        Warn_Scan.Text = Lang.T("WarnScanDone");
        Btn_Forget.Visibility = Visibility.Visible;
        Warn_Bar.Visibility = Visibility.Visible;
    }

    /// <summary>
    /// Puts the "forget cached folders" offer on screen and keeps it there.
    /// </summary>
    /// <remarks>
    /// Raised by a finding rather than by an event: rows that exist only in the server's
    /// memory are what the button cures, and they are made by deleting things, which no
    /// library scan is involved in. It stays until it is used - it first vanished on the next
    /// poll five seconds later, which is long enough to see and not long enough to reach.
    /// </remarks>
    private void OfferForget()
    {
        _forgetOffered = true;
        Warn_Scan.Text = Lang.T("WarnCacheOnly");
        Btn_Forget.Visibility = Visibility.Visible;
        Warn_Bar.Visibility = Visibility.Visible;
    }

    /// <summary>
    /// Asks the plugin to drop Jellyfin's cached folder children.
    /// </summary>
    /// <remarks>
    /// On a click and never otherwise. It changes the server, and it is cheap rather than
    /// free: nothing is loaded, everything is reloaded when next asked for.
    /// </remarks>
    private void ForgetCachedChildren()
    {
        Btn_Forget.IsEnabled = false;
        Status_Text.Text = Lang.T("StForgetAsking");
        Task.Run(() => ServerControl.ForgetCachedChildren(_session.Client))
            .ContinueWith(
                t => Dispatcher.InvokeAsync(() =>
                {
                    Btn_Forget.IsEnabled = true;
                    if (!t.IsCompletedSuccessfully)
                    {
                        Status_Text.Text = Lang.T(
                            "StForgetFailed", t.Exception?.GetBaseException().Message ?? string.Empty);
                        return;
                    }

                    Status_Text.Text = Lang.T("StForgetDone", t.Result.Count);
                    Log.Info("cleared the cached children of " + t.Result.Count + " folder(s)");
                    _forgetOffered = false;
                    Warn_Bar.Visibility = Visibility.Collapsed;
                    Btn_Forget.Visibility = Visibility.Collapsed;
                }),
                TaskScheduler.Default);
    }

    /// <summary>
    /// Asks who is playing something and puts the number in the restart button.
    /// </summary>
    /// <remarks>
    /// Quietly: a server that is unreachable - which it is, for a while, after this very
    /// button has been pressed - leaves the caption as it was rather than raising an error
    /// about a number nobody asked for. The button itself still says what happened when it
    /// is used.
    /// </remarks>
    private void PollSessions()
        => Task.Run(() => ServerControl.Sessions(_session.Client).Count(s => s.IsPlaying))
            .ContinueWith(
                t =>
                {
                    if (t.IsCompletedSuccessfully)
                    {
                        Dispatcher.InvokeAsync(() => ShowPlayingCount(t.Result));
                    }
                },
                TaskScheduler.Default);

    /// <summary>
    /// Writes the number of sessions playing something into the restart button.
    /// </summary>
    /// <param name="playing">How many.</param>
    /// <remarks>
    /// <para>
    /// Nothing in brackets when nobody is watching - a "(0)" would be a number to read on
    /// every glance, and the only state worth noticing here is the other one.
    /// </para>
    /// <para>
    /// The number carries a warning sign, because a bare "(1)" reads as a count and this one
    /// is a reason not to press the button. U+26A0 rather than the emoji sequence with U+FE0F:
    /// rendered offscreen at three times scale, the two are pixel for pixel the same monochrome
    /// triangle in this window's font, so the variation selector buys nothing and would only
    /// put an invisible character into the language files.
    /// </para>
    /// <para>
    /// Composed through a language key rather than glued together here. There is no
    /// user-visible text in this file otherwise, and the bracket was the one exception - which
    /// also meant a translation could not move the sign or drop the brackets.
    /// </para>
    /// </remarks>
    private void ShowPlayingCount(int playing)
    {
        if (!_buttonLabels.TryGetValue("Restart", out var label))
        {
            return;
        }

        label.Text = playing > 0
            ? Lang.T("ToolbarRestartPlaying", Lang.T("ToolbarRestart"), playing)
            : Lang.T("ToolbarRestart");
    }

    /// <summary>
    /// Restarts the server, after showing who is on it.
    /// </summary>
    /// <remarks>
    /// <para>
    /// It exists because of what a removal leaves behind: the entries are out of the database
    /// - the plugin's database route answers empty - but Jellyfin keeps serving them from
    /// memory, so the tab shows the same rows and a removal that worked reads as one that did
    /// not. There is no endpoint that clears that; a restart is what does.
    /// </para>
    /// <para>
    /// The sessions come first, and they are the point of the dialog rather than decoration:
    /// restarting a server somebody is watching is the one mistake this button can make. A
    /// session is not the same as a person, though - measured, five sessions of which three
    /// had last been heard from days earlier - so what is playing is counted separately and
    /// named.
    /// </para>
    /// </remarks>
    private void RestartServer()
    {
        Status_Text.Text = Lang.T("StRestartAsking");
        Task.Run(() => ServerControl.Sessions(_session.Client))
            .ContinueWith(
                t => Dispatcher.InvokeAsync(() =>
                {
                    if (!t.IsCompletedSuccessfully)
                    {
                        Status_Text.Text = Lang.T(
                            "StRestartNoSessions", t.Exception?.GetBaseException().Message ?? string.Empty);
                        return;
                    }

                    var sessions = t.Result;
                    var playing = sessions.Count(s => s.IsPlaying);
                    ShowPlayingCount(playing);
                    Status_Text.Text = Lang.T("StSessions", sessions.Count, playing);

                    if (!Confirm(
                            Lang.T("AskRestartTitle"),
                            Lang.T("AskRestart", sessions.Count, playing),
                            ServerControl.Describe(Lang, sessions)))
                    {
                        Status_Text.Text = Lang.T("StRestartCancelled");
                        return;
                    }

                    var status = ServerControl.Restart(_session.Client);
                    Log.Info("asked the server to restart: " + (status?.ToString() ?? "connection dropped, which is normal"));
                    Status_Text.Text = Lang.T("StRestartSent");
                }),
                TaskScheduler.Default);
    }

    /// <summary>
    /// Asks, then removes - with the list the server says is really there.
    /// </summary>
    /// <param name="victims">Everything to remove, deepest first.</param>
    private void RemoveConfirmed(IReadOnlyList<Victim> victims)
    {
        // A row that only named a path can resolve to nothing - the database holds no entry
        // under it. That is an answer, not an error, and it has to be said rather than shown
        // as a confirmation dialog listing zero entries.
        if (victims.Count == 0)
        {
            Status_Text.Text = Lang.T("StRemoveNothingUnderPath");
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

                    // And then ask the DATABASE, because the rescan below cannot answer the
                    // question the user actually has. Measured: after a removal the plugin's
                    // database route said empty for all three folders while the list query
                    // still returned 58 entries - so the rows come back and a removal that
                    // worked looks like one that failed. Off the UI thread, then said plainly.
                    Task.Run(() => Removal.StillInDatabase(_session.Client, victims))
                        .ContinueWith(
                            check => Dispatcher.InvokeAsync(() =>
                            {
                                if (!check.IsCompletedSuccessfully || check.Result < 0)
                                {
                                    return;
                                }

                                var line = check.Result == 0
                                    ? Lang.T("StRemoveVerifiedGone")
                                    : Lang.T("StRemoveVerifiedLeft", check.Result);
                                Log.Info(line);
                                Status_Text.Text += "  " + line;
                            }),
                            TaskScheduler.Default);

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

    /// <summary>
    /// Searches Everything for the row's season.
    /// </summary>
    /// <param name="row">The picked row.</param>
    /// <remarks>
    /// For a missing episode there is no folder on the row, so the season's own path is
    /// fetched - the same round trip "Open folder" makes, and off the UI thread for the same
    /// reason. A season that exists only at the provider has no path either, and then the
    /// search is <c>Series Sxx</c>: the file may be sitting on a disk under a release name
    /// that never reached the library, which is exactly what this button is for.
    /// </remarks>
    private void EverythingSeason(object? row)
    {
        if (row is not MissingRow missing)
        {
            Everything(RowFacts.ReleaseFolderName(row));
            return;
        }

        var fallback = RowFacts.SeasonName(row);
        var seasonId = missing.SeasonId;
        Task.Run(() => _session.Client.GetJson<PathOnly>("/Items/" + seasonId + "?fields=Path").Path)
            .ContinueWith(
                t => Dispatcher.InvokeAsync(() =>
                {
                    var folder = t.IsCompletedSuccessfully ? ToWindowsPath(t.Result) : null;
                    var leaf = folder?.TrimEnd('/', '\\').Split('/', '\\').LastOrDefault();
                    Everything(string.IsNullOrWhiteSpace(leaf) ? fallback : leaf);
                }),
                TaskScheduler.Default);
    }

    /// <summary>Runs Everything with a search term.</summary>
    /// <param name="term">What to look for.</param>
    /// <remarks>
    /// <c>-newwindow -search</c>, the same call the PowerShell tool makes, so a search opens
    /// beside whatever is already up rather than replacing it. <c>EverythingPrefix</c> goes
    /// in front of the term when there is one: the PowerShell tool always sent <c>frfo:</c>,
    /// which is one person's named filter, so here it is a setting and the default is to
    /// send the term alone.
    /// </remarks>
    private void Everything(string? term)
    {
        if (string.IsNullOrWhiteSpace(term))
        {
            return;
        }

        // The path comes out of a config file that may be older than the machine it runs on.
        // Process.Start on a path that has moved throws, and nothing here caught it - the
        // window would have died on a click. Both messages were already in lang\*.json,
        // promised and never sent, which is the same gap the log tabs' search boxes had.
        var exe = _session.Config.EverythingPath;
        if (string.IsNullOrWhiteSpace(exe))
        {
            Status_Text.Text = Lang.T("StNoEverythingPath");
            return;
        }

        if (!System.IO.File.Exists(exe))
        {
            Status_Text.Text = Lang.T("StEverythingMissing", exe);
            return;
        }

        var query = EverythingQuery(_session.Config.EverythingPrefix, term);
        Status_Text.Text = Lang.T("StEverythingSearch", query);
        StartDetached(exe, ["-newwindow", "-search", query]);
    }

    /// <summary>
    /// Composes the Everything query: the configured prefix, then the term.
    /// </summary>
    /// <param name="prefix">What the config puts in front, or null.</param>
    /// <param name="term">What to look for.</param>
    /// <returns>The query as Everything will receive it.</returns>
    /// <remarks>
    /// A line of its own so it can be measured. The alternative is a probe that has to
    /// actually start Everything to find out what was sent - and the check above, which is
    /// there because a path in a config file can be older than the machine, stops before
    /// anything is composed.
    /// </remarks>
    public static string EverythingQuery(string? prefix, string term)
        => string.IsNullOrWhiteSpace(prefix) ? term : prefix + term;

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

    /// <summary>Starts something and lets it live on its own.</summary>
    /// <param name="fileName">The program, or a URL for the shell to resolve.</param>
    /// <param name="arguments">Its arguments, each quoted separately.</param>
    /// <remarks>
    /// Guarded, because every caller is a click: a URL with no browser association and a
    /// configured exe that has moved both throw out of <see cref="Process.Start(ProcessStartInfo)"/>,
    /// and an unhandled exception on the dispatcher takes the window with it. The message for
    /// it was in the language files from the start and had never been sent.
    /// </remarks>
    private void StartDetached(string fileName, string[]? arguments)
    {
        var info = new ProcessStartInfo(fileName) { UseShellExecute = true };
        foreach (var argument in arguments ?? [])
        {
            info.ArgumentList.Add(argument);
        }

        try
        {
            Process.Start(info);
        }
        catch (System.ComponentModel.Win32Exception ex)
        {
            Status_Text.Text = Lang.T("StStartFailed", ex.Message);
        }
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

            // Ctrl+Tab walks the tabs, wherever the focus happens to be. Here rather than on
            // each control, because a DataGrid claims Tab with any modifier and so would the
            // handler that frees plain Tab from the grids - the two would have fought over
            // it. The window sees the key first, so this settles it in one place.
            case Key.Tab:
                StepTab((Keyboard.Modifiers & ModifierKeys.Shift) != 0 ? -1 : 1);
                e.Handled = true;
                break;
        }
    }

    /// <summary>Moves to the next or previous tab, wrapping round.</summary>
    /// <param name="delta">+1 forwards, -1 back.</param>
    private void StepTab(int delta)
    {
        var count = Tabs_Main.Items.Count;
        if (count == 0)
        {
            return;
        }

        Tabs_Main.SelectedIndex = ((Tabs_Main.SelectedIndex + delta) % count + count) % count;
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
        SetTabStrip(_state.Flag("TabsOnTheSide"));

        // The regex modes are NOT restored here. Each box reads its own when its template is
        // applied, which is the only moment the switch inside it exists - and it removes the
        // question of whether a box was wired before or after this ran.
        if (_state.Flag("Maximized")) { this.WindowState = System.Windows.WindowState.Maximized; }

        foreach (var page in _pages.Values)
        {
            page.RestoreColumns(_state);
        }
    }

    /// <summary>
    /// Gets or sets a value indicating whether this window may write the state file.
    /// </summary>
    /// <remarks>
    /// Off for the offscreen render. That window sits at -10000,-10000 at the default size
    /// and nobody arranged it, so saving its position writes coordinates no screen has over
    /// the ones the user chose. The bounds check on the way back in rejects them, so the
    /// window still opens - it just opens somewhere else, and the position is gone.
    /// Measured, after several screenshot runs had quietly replaced 4478,973 with
    /// -10000,-10000.
    /// </remarks>
    public bool MaySaveState { get; set; } = true;

    /// <summary>
    /// Gets or sets a value indicating whether the four expensive checks are left unstarted.
    /// </summary>
    /// <remarks>
    /// <para>
    /// For the acceptance probes and for <c>--skip-slow-tabs</c>. Measured over a full sweep
    /// on 2026-08-24: flatten, localimage, stale and childless are 911 of 1,258 scan-seconds,
    /// and most probes want a window with tabs and rows in it rather than those four answers.
    /// </para>
    /// <para>
    /// A probe that DOES need one of them must leave this off - probe-rowmenu picks a row on
    /// the childless tab, and an empty tab there would send it back to the failure it was
    /// repaired from. Skipping a check is not the same as having nothing to check.
    /// </para>
    /// </remarks>
    public bool SkipSlowScans { get; set; }

    /// <summary>
    /// Gets or sets a value indicating whether the window starts no checks at all when it opens.
    /// </summary>
    /// <remarks>
    /// For the acceptance probes that test the window's controls rather than its findings.
    /// Every finished check binds its rows on the UI thread - "Missing episodes" is 3,928 of
    /// them - and a stall of a few hundred ms in the middle of a timed measurement breaks it.
    /// Measured 2026-09-29: probe-scroll-smooth went red in two of three runs while the checks
    /// were landing, once on notches that have no timing to break. Waiting for them instead is
    /// no way out while two share a library query that takes minutes against the server.
    /// </remarks>
    public bool SkipScans { get; set; }

    /// <summary>
    /// Gets or sets how a yes/no question is put to the user.
    /// </summary>
    /// <remarks>
    /// A delegate rather than a call to <see cref="MessageBox"/> in place, for the same
    /// reason <see cref="MaySaveState"/> exists: a modal box stops the dispatcher, so a probe
    /// that clicked the button would hang rather than measure. Replacing this tests both
    /// answers deterministically, and the default is the real dialog with Cancel preselected.
    /// </remarks>
    public Func<string, string, IReadOnlyList<string>, bool> Confirm
    {
        get => _confirm ??= (title, question, lines) => Ask.YesNo(this, Lang, _zoom, title, question, lines);
        set => _confirm = value;
    }

    private Func<string, string, IReadOnlyList<string>, bool>? _confirm;

    private void SaveState()
    {
        if (!MaySaveState)
        {
            return;
        }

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

        // A key the PowerShell tool knows nothing about. Safe, because the state file is
        // PATCHED rather than rewritten - its own keys survive this build and this one
        // survives it.
        _state.Set("TabsOnTheSide", Tabs_Main.TabStripPlacement == Dock.Left);

        // One key per box now: "RegexSearch.Global" and "RegexSearch.<tab>". The old single
        // "RegexSearch" is simply left behind rather than migrated - a state file is cheap to
        // rewrite once, and translation code for it would outlive the reason for it.
        foreach (var box in _searchBoxes)
        {
            _state.Set(_regexStateKey[box], IsRegexOn(box));
        }

        foreach (var page in _pages.Values)
        {
            page.SaveColumns(_state);
            page.SaveSplit(_state);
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

        // A path off THIS tab is very often gone - that is what the finding says - and
        // Explorer given a path that does not exist opens the user's Documents instead,
        // which looks like the tool sent them somewhere at random. So walk up to the first
        // folder that does exist and say so. Only if nothing on the way exists is there
        // nothing to open.
        if (!Directory.Exists(win) && !File.Exists(win))
        {
            var parent = Directory.GetParent(win);
            while (parent is not null && !parent.Exists)
            {
                parent = parent.Parent;
            }

            if (parent is null)
            {
                Status_Text.Text = Lang.T("StFolderUnreachable", win);
                return;
            }

            Status_Text.Text = Lang.T("StOpenedParent", win, parent.FullName);
            Explore(ExplorerCommand.Argument(parent.FullName, true));
            return;
        }

        Status_Text.Text = Lang.T("StOpening", win);
        Explore(ExplorerCommand.Argument(win, Directory.Exists(win)));
    }

    /// <summary>Opens Explorer on something.</summary>
    /// <param name="argument">The whole command line after the exe, from
    /// <see cref="ExplorerCommand.Argument"/>.</param>
    /// <remarks>
    /// One argument rather than <see cref="StartDetached"/>: the comma and the quotes belong
    /// together and <c>ArgumentList</c> would quote them apart. Which of the two forms to use
    /// is decided in <see cref="ExplorerCommand"/>, where it can be checked.
    /// </remarks>
    private void Explore(string argument)
    {
        try
        {
            Process.Start(new ProcessStartInfo("explorer.exe", argument) { UseShellExecute = true });
        }
        catch (System.ComponentModel.Win32Exception ex)
        {
            Status_Text.Text = Lang.T("StStartFailed", ex.Message);
        }
    }

    private string? ToWindowsPath(string? jellyfinPath) => _paths.ToWindows(jellyfinPath);

    private sealed class PathOnly
    {
        public string? Path { get; set; }
    }

    private sealed class SystemInfo
    {
        public string? Id { get; set; }

        public string? ServerName { get; set; }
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
        TextBlock warning,
        TextBox filter,
        Func<bool> regexSearch,
        GroupStyle? groupStyle,
        GroupStyle? subGroupStyle,
        OkPane? ok = null)
    {
        private ICollectionView? _view;
        private ICollectionView? _okView;
        private IReadOnlyList<IScanRow> _lastRows = [];
        private string _needle = string.Empty;
        private SearchQuery _query = SearchQuery.Empty;
        private int _matches;
        private bool _viewStale;
        private bool _loading;
        private IReadOnlyList<string> _splitGroups = [];
        private int[] _splitTotals = [];
        private int[] _splitMatches = [];
        private TextBlock? _splitHeader;

        /// <summary>Gets this tab's own filter box.</summary>
        /// <remarks>
        /// Exposed so the window can tell which page a box belongs to when that box's regex
        /// switch is flipped. Matching on the object is exact; matching on the tab key would
        /// mean keeping a second mapping in step with this one.
        /// </remarks>
        public TextBox FilterBox => filter;

        /// <summary>Gets whether the global search covers this tab.</summary>
        /// <remarks>
        /// The two log tabs are out. Neither lists library findings - one is what this tool
        /// did, the other is what the server did - so a needle meant for a series name would
        /// only ever hide their rows for reasons that have nothing to do with the search.
        /// They keep a box of their own instead.
        /// </remarks>
        public bool TakesGlobalSearch => Definition.Key is not ("AppLog" or "Log");

        /// <summary>Gets how many real rows the current needle matches.</summary>
        public int MatchCount => _matches;

        /// <summary>Gets what this tab is.</summary>
        public TabDefinition Definition { get; } = definition;

        /// <summary>Gets the second list beneath this tab, or null.</summary>
        public OkPane? Ok { get; } = ok;

        /// <summary>Gets what is picked in the UPPER grid only.</summary>
        /// <remarks>
        /// For "mark as OK", which means one thing and not the other: it takes rows out of
        /// the list still to work through, so reading a selection in the lower grid would be
        /// marking something already marked.
        /// </remarks>
        public IReadOnlyList<object> PendingSelection => grid.SelectedItems.Cast<object>().ToList();

        /// <summary>Gets the row the user has picked, or null.</summary>
        public object? SelectedRow => SelectedRows.FirstOrDefault();

        /// <summary>
        /// Gets every picked row - the grids allow more than one.
        /// </summary>
        /// <remarks>
        /// The upper grid wins when it has a selection, otherwise the lower one. Both hold the
        /// same kind of row, so the toolbar, the diagnosis and the double-click work in either
        /// without knowing which is which.
        /// </remarks>
        public IReadOnlyList<object> SelectedRows
        {
            get
            {
                var upper = grid.SelectedItems.Cast<object>().ToList();
                return upper.Count > 0 || Ok is null ? upper : Ok.Grid.SelectedItems.Cast<object>().ToList();
            }
        }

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

        /// <summary>Shows a warning above the rows, or takes it away.</summary>
        /// <param name="text">What to say, or null for nothing.</param>
        /// <remarks>
        /// Above the rows and not instead of them: the rows are real, they were just found
        /// the slow way. Somebody who sees only a warning would think the check failed.
        /// </remarks>
        public void ShowWarning(string? text)
        {
            warning.Text = text ?? string.Empty;
            warning.Visibility = text is null ? Visibility.Collapsed : Visibility.Visible;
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
        /// <summary>Gets the rows this tab last received.</summary>
        public IReadOnlyList<IScanRow> Rows => _lastRows;

        /// <summary>
        /// Gets a value indicating whether a scan has filled this tab at least once.
        /// </summary>
        /// <remarks>
        /// Not the same as "has no rows". A tab behind a button that was never pressed is
        /// empty too, and the history must not write a zero for it - see WriteHistory.
        /// </remarks>
        public bool HasRun { get; private set; }

        /// <summary>
        /// Gets how many findings this tab still has open.
        /// </summary>
        /// <remarks>
        /// <para>
        /// Deliberately NOT the number in the tab header. That one counts <c>_lastRows</c>,
        /// which on a tab with a lower "checked &amp; OK" list holds the acknowledged rows too -
        /// <c>Subtitles (3/2936)</c> is by design, because a search has to say what it searched
        /// through. A window title that summed those would barely move as work got done, which
        /// is the one thing it is there to show.
        /// </para>
        /// <para>
        /// So this is what the UPPER grid shows: what came back from the scan, minus the rows
        /// marked OK, minus the placeholders that only hold an empty group's heading open.
        /// </para>
        /// </remarks>
        public int OpenFindings { get; private set; }

        /// <summary>Puts the tab back to how it looked before its check had ever run.</summary>
        /// <param name="text">Why it is empty, shown in place of the grid.</param>
        /// <remarks>
        /// <para>
        /// The rows go, and that is the point rather than a side effect: after a refresh that
        /// deliberately left this check out, the rows are a measurement from BEFORE it, and a
        /// window showing them beside freshly measured tabs claims a common timestamp it does
        /// not have. Emptying without saying so would be worse still - a tab that quietly went
        /// from nine findings to none reads as "fixed".
        /// </para>
        /// <para>
        /// <see cref="HasRun"/> going back to false is what the history and the "load slow
        /// tabs" button both hang on: the tab is absent from the history rather than a zero,
        /// and the button becomes pressable again.
        /// </para>
        /// </remarks>
        public void MarkUnloaded(string text)
        {
            if (!HasRun)
            {
                return;
            }

            _lastRows = [];
            HasRun = false;
            OpenFindings = 0;
            _view = null;
            _viewStale = false;
            FindSplitGroups();

            // Straight to the plain header, not through UpdateHeader: that one counts, and a
            // count is exactly what must not appear here - "(0)" is an answer.
            item.Header = header;
            item.Tag = null;
            grid.ItemsSource = null;
            ShowWarning(null);
            ShowMessage(text);
        }

        public void Bind(IReadOnlyList<IScanRow> rows)
        {
            _lastRows = rows;
            HasRun = true;
            FindSplitGroups();
            message.Visibility = Visibility.Collapsed;
            grid.Visibility = Visibility.Visible;

            if (Ok is not null)
            {
                rows = BindOk(rows);
            }

            // AFTER the OK split, so marking a row as OK really lowers the number in the title.
            // Before it, "mark as OK" would move a row from one grid to the other and change
            // nothing that the reader can see - which is the opposite of what the button says.
            OpenFindings = rows.Count(r => !r.IsPlaceholder);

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

                // ONE GroupStyle per level, in order. WPF takes entry N for level N and falls
                // back to the last one - which is why a single entry gave the season headings
                // the same weight and the same indent as the series headings, and the two
                // could not be told apart.
                if (grid.GroupStyle.Count == 0)
                {
                    grid.GroupStyle.Add(groupStyle);
                    if (Definition.GroupBy.Count > 1 && subGroupStyle is not null)
                    {
                        grid.GroupStyle.Add(subGroupStyle);
                    }
                }
            }

            _viewStale = false;
            ApplyFilter();
            Recount();
        }

        /// <summary>Gets the needle this tab filters by.</summary>
        /// <remarks>
        /// The global box for the findings tabs, its own box for the two log tabs. One place
        /// decides, so nothing can filter by one and count by the other.
        /// </remarks>
        private string Needle => TakesGlobalSearch ? _needle : filter.Text.Trim();

        /// <summary>Gets the matcher for this tab's own columns, resolved once.</summary>
        private RowText Text { get; } = new(
            definition.Columns.Select(c => c.Binding)
                .Concat(definition.GroupBy)
                .Distinct(StringComparer.Ordinal)
                .ToList());

        /// <summary>Gets the matcher for the lower "checked & OK" grid, which shows other columns.</summary>
        private RowText? OkText { get; } = definition.OkColumns is null ? null : new RowText(
            definition.OkColumns.Select(c => c.Binding)
                .Concat(definition.GroupBy)
                .Distinct(StringComparer.Ordinal)
                .ToList());

        /// <summary>
        /// Writes the tab header: the total, and the matches when something is being searched.
        /// </summary>
        /// <remarks>
        /// <c>Subtitles (3/2936)</c> rather than a bare <c>(3)</c>: with the total gone one
        /// cannot tell a tab that has three findings from a tab that has three thousand and
        /// is showing three of them.
        /// </remarks>
        private void UpdateHeader()
        {
            // The app log writes its own header - lines, warnings and errors, each in its own
            // colour - and it has no scan behind it, so _lastRows is empty and the count here
            // would be a confident zero. It was: the tab read "App log (0)" however many
            // lines the log held, because this method ran on every filter change and put a
            // plain string over the three-part one.
            if (Definition.ScanKey is null)
            {
                return;
            }

            // A tab that has never been filled has no number to show. SetLoading lands here
            // before the first answer and again after a check that failed or measured nothing,
            // and each time it wrote "(0)" - a measurement where none was made. Found on the
            // audio-language tab, which measures nothing until a language is picked.
            if (!HasRun)
            {
                item.Header = header;
                item.Tag = _loading ? "loading" : null;
                return;
            }

            var total = _lastRows.Count(r => !r.IsPlaceholder);
            if (_splitGroups.Count > 1)
            {
                _splitHeader ??= new TextBlock();
                FillSplitHeader(_splitHeader);
                if (!ReferenceEquals(item.Header, _splitHeader))
                {
                    item.Header = _splitHeader;
                }
            }
            else
            {
                item.Header = Needle.Length == 0
                    ? string.Create(CultureInfo.InvariantCulture, $"{header} ({total})")
                    : string.Create(CultureInfo.InvariantCulture, $"{header} ({_matches}/{total})");
            }

            // Tint the tab when it holds something, from the number the header SHOWS - so a
            // search lights up the tabs with hits and leaves the rest plain. The two log tabs
            // are out: TakesGlobalSearch is the same distinction, made once.
            //
            // "Still counting" is decided HERE and not where the scan starts, and that is the
            // point of putting it in this method: the tag is written again on every filter
            // change, so a tag set elsewhere would be wiped the moment somebody typed in the
            // search box while a scan was running - the tint would vanish halfway through for
            // no reason the reader could see.
            var shown = Needle.Length == 0 ? total : _matches;
            item.Tag = _loading ? "loading"
                : TakesGlobalSearch && shown > 0 ? "hits"
                : null;
        }

        /// <summary>
        /// Says whether this tab's scan is still running, and repaints the header.
        /// </summary>
        /// <param name="running">True while the scan is on its way.</param>
        /// <remarks>
        /// The number in the header is left alone on purpose. A tab that says "(38)" while it
        /// recounts is showing the LAST answer, which is true until the new one arrives; the
        /// tint is what says not to trust it yet. Blanking it instead would replace a stale
        /// number with no number, and "(0)" would be worse still - that is a measurement, and
        /// nothing has been measured.
        /// </remarks>
        internal void SetLoading(bool running)
        {
            _loading = running;
            UpdateHeader();
        }

        /// <summary>
        /// Works out whether this tab's header shows one number or one per group.
        /// </summary>
        /// <remarks>
        /// The decision itself is in <see cref="TabHeader.Split"/>, where it can be checked
        /// without a window. What is left here is the counting, which has to happen against
        /// this tab's own rows.
        /// </remarks>
        private void FindSplitGroups()
        {
            _splitGroups = TabHeader.Split(_lastRows);
            _splitTotals = new int[_splitGroups.Count];
            _splitMatches = new int[_splitGroups.Count];

            foreach (var row in _lastRows)
            {
                if (row.IsPlaceholder)
                {
                    continue;
                }

                var i = GroupIndex(row.Group);
                if (i >= 0)
                {
                    _splitTotals[i]++;
                }
            }
        }

        /// <summary>Finds a group's position in the header, or -1.</summary>
        /// <param name="group">The row's heading.</param>
        /// <returns>Its index, or -1 when this tab does not split.</returns>
        /// <remarks>
        /// A linear walk on purpose: there are two or three of them, and a dictionary would
        /// cost more to build than it ever saves.
        /// </remarks>
        private int GroupIndex(string group)
        {
            for (var i = 0; i < _splitGroups.Count; i++)
            {
                if (string.Equals(_splitGroups[i], group, StringComparison.Ordinal))
                {
                    return i;
                }
            }

            return -1;
        }

        /// <summary>
        /// Writes "One folder per episode (14 + 90)", with the first number red where it is
        /// the group that needs doing.
        /// </summary>
        /// <param name="block">The header element, reused rather than replaced.</param>
        /// <remarks>
        /// <para>
        /// A TabItem.Header takes any element, so this is a run of Runs rather than one string
        /// that could only have one colour - the same shape the app-log header has used for
        /// its warning and error counts all along.
        /// </para>
        /// <para>
        /// While something is being searched each group shows matches over total, so a needle
        /// that hits nothing in the group that matters reads "(0/14 + 3/90)" rather than a
        /// promising "(3/104)".
        /// </para>
        /// </remarks>
        private void FillSplitHeader(TextBlock block)
        {
            var inv = CultureInfo.InvariantCulture;
            var searching = Needle.Length > 0;

            block.Inlines.Clear();
            block.Inlines.Add(new Run(header + " ("));

            for (var i = 0; i < _splitGroups.Count; i++)
            {
                if (i > 0)
                {
                    block.Inlines.Add(new Run(" + "));
                }

                var run = new Run(searching
                    ? string.Create(inv, $"{_splitMatches[i]}/{_splitTotals[i]}")
                    : _splitTotals[i].ToString(inv));

                // Bold only while there is something in it, like the app log: a red zero that
                // shouts every time the group is EMPTY teaches the reader to stop looking.
                if (i == 0 && Definition.FirstGroupIsSevere)
                {
                    run.Foreground = Brushes.Firebrick;
                    run.FontWeight = (searching ? _splitMatches[i] : _splitTotals[i]) > 0
                        ? FontWeights.Bold
                        : FontWeights.Normal;
                }

                block.Inlines.Add(run);
            }

            block.Inlines.Add(new Run(")"));
        }

        /// <summary>
        /// Takes a new needle: counts the matches, but does not rebuild the view.
        /// </summary>
        /// <param name="needle">What to look for, or empty to show everything.</param>
        /// <param name="query">The same thing parsed - once for all thirteen tabs, not once each.</param>
        /// <remarks>
        /// <para>
        /// Counting and rebuilding are separated because they cost wildly different amounts.
        /// Measured across all thirteen tabs, filtering them the old way - predicate plus
        /// <c>Refresh()</c> plus the regrouping and relayout that follows - came to 677 ms,
        /// which is unusable on every keystroke.
        /// </para>
        /// <para>
        /// The counting is the cheap half and it is the half the tab headers need. The
        /// rebuild is only wanted for the tab somebody is actually looking at, so the rest
        /// are marked stale and rebuilt when they are selected.
        /// </para>
        /// </remarks>
        public void SetNeedle(string needle, SearchQuery query)
        {
            // The needle can be unchanged while the QUERY is not - flipping the regex switch
            // leaves the same text meaning something else. So both are compared, not just the
            // text, or the switch would do nothing until the next keystroke.
            if (string.Equals(_needle, needle, StringComparison.Ordinal) && ReferenceEquals(_query, query))
            {
                return;
            }

            _needle = needle;
            _query = query;
            _viewStale = true;
            Recount();
        }

        /// <summary>Counts what the current query matches, without touching the view.</summary>
        /// <remarks>
        /// One pass for the total and for the per-group counts together. Two passes would be
        /// easier to read and would run <see cref="RowText.Matches"/> twice per row on every
        /// keystroke - and that method is the expensive half of a search across every tab.
        /// </remarks>
        private void Recount()
        {
            _matches = 0;
            Array.Clear(_splitMatches);

            foreach (var row in _lastRows)
            {
                if (row.IsPlaceholder || (!_query.IsEmpty && !Text.Matches(row, _query)))
                {
                    continue;
                }

                _matches++;

                if (_splitGroups.Count > 0)
                {
                    var i = GroupIndex(row.Group);
                    if (i >= 0)
                    {
                        _splitMatches[i]++;
                    }
                }
            }

            UpdateHeader();
        }

        /// <summary>
        /// Refilters and recounts, for a tab that has a box of its own.
        /// </summary>
        /// <remarks>
        /// A broken pattern leaves the rows alone and marks the box instead - the same rule
        /// the global box follows, and for the same reason: an empty list looks like an
        /// answer.
        /// </remarks>
        public void ApplyFilterAndCount()
        {
            if (!SearchQuery.TryParse(Needle, regexSearch(), out var query, out _))
            {
                SearchBox.SetIsInvalid(filter, true);
                return;
            }

            SearchBox.SetIsInvalid(filter, false);
            _query = query;
            ApplyFilter();
            Recount();
        }

        /// <summary>
        /// Rebuilds the view if a needle arrived while this tab was not being looked at.
        /// </summary>
        public void EnsureFiltered()
        {
            if (!_viewStale)
            {
                return;
            }

            _viewStale = false;
            ApplyFilter();
        }

        /// <summary>
        /// Points this page at a collection that fills itself, rather than at a scan's rows.
        /// </summary>
        /// <param name="rows">The live collection - the app log.</param>
        /// <remarks>
        /// The grid used to be given the collection directly, which left this page without a
        /// view: <see cref="ApplyFilter"/> had nothing to filter and the box on that tab did
        /// nothing at all. Going through the view also means new lines still appear as they
        /// are written, filtered along with the rest.
        /// </remarks>
        public void BindLive(System.Collections.IEnumerable rows)
        {
            _view = CollectionViewSource.GetDefaultView(rows);
            grid.ItemsSource = _view;
        }

        /// <summary>Splits the last scan again, after a decision changed.</summary>
        /// <remarks>
        /// From the rows that are already here, not from the server: marking a row as fine
        /// says nothing about the library, so a re-scan would cost seconds and answer the
        /// same question.
        /// </remarks>
        public void Rebind() => Bind(_lastRows);

        /// <summary>
        /// Fills the lower grid and hands back what is left for the upper one.
        /// </summary>
        /// <param name="rows">Everything the scan returned.</param>
        /// <returns>The rows still to be looked at.</returns>
        private IReadOnlyList<IScanRow> BindOk(IReadOnlyList<IScanRow> rows)
        {
            var pane = Ok!;

            // Everything, not a filtered subset: which rows the list recognises is the list's
            // decision now, and the two tabs recognise different ones. Filtering here was what
            // made this method belong to one tab.
            var split = pane.List.Split(rows.Cast<object>(), pane.MissingLabel);

            // A re-keyed decision is only in memory until this: the folder moved, and the
            // next start would find the old path again and show the row as unchecked.
            if (split.Migrated)
            {
                pane.List.Save();
            }

            _okView = CollectionViewSource.GetDefaultView(split.Ok);
            pane.Grid.ItemsSource = _okView;
            pane.Grid.UpdateLayout();
            pane.Label.Text = string.Create(
                CultureInfo.InvariantCulture, $"{pane.LabelText} ({split.Ok.Count})");
            var pending = split.Pending.Cast<IScanRow>().ToList();

            // Everything filed below left the upper grid bare - no heading, no line - where every
            // other tab says "nothing found". The scan's own placeholder cannot say it here: the
            // scan did find rows, and it is this split that took them all away.
            if (pane.EmptyRow is not null && !pending.Any(r => !r.IsPlaceholder))
            {
                pending.Add(pane.EmptyRow());
            }

            return pending;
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
            // Both views, over each one's OWN columns: the lower list shows the reason and the
            // date, which the upper one does not, and typing a reason has to find it.
            Filter(_view, Text);
            Filter(_okView, OkText);
        }

        /// <summary>Puts back the column widths from the last run.</summary>
        /// <param name="state">The remembered state.</param>
        public void RestoreColumns(WindowSettings state)
        {
            foreach (var target in Grids())
            {
                var widths = state.Columns(target.Name);
                foreach (var column in target.Columns.OfType<DataGridTextColumn>())
                {
                    if (column.Binding is Binding binding
                        && binding.Path?.Path is { } path
                        && widths.TryGetValue(path, out var width))
                    {
                        column.Width = width;
                    }
                }
            }
        }

        /// <summary>Remembers the column widths.</summary>
        /// <param name="state">Where to put them.</param>
        public void SaveColumns(WindowSettings state)
        {
            foreach (var target in Grids())
            {
                var widths = new Dictionary<string, double>(StringComparer.Ordinal);
                foreach (var column in target.Columns.OfType<DataGridTextColumn>())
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
                    state.SetColumns(target.Name, widths);
                }
            }
        }

        /// <summary>Remembers how the two lists share the height.</summary>
        /// <param name="state">Where to put it.</param>
        public void SaveSplit(WindowSettings state)
        {
            if (Ok?.Rows is not { Count: 3 } rows)
            {
                return;
            }

            state.Set("Split_" + Definition.Key + "_Top", rows[0].Height.Value);
            state.Set("Split_" + Definition.Key + "_Bottom", rows[2].Height.Value);
        }

        /// <summary>
        /// Every grid this tab has, so nothing that walks them can miss the second one.
        /// </summary>
        /// <returns>One grid, or two.</returns>
        private IEnumerable<DataGrid> Grids()
        {
            yield return grid;
            if (Ok is not null)
            {
                yield return Ok.Grid;
            }
        }

        private void Filter(ICollectionView? view, RowText? text)
        {
            if (view is null || text is null)
            {
                return;
            }

            var query = _query;
            if (query.IsEmpty)
            {
                view.Filter = null;
                view.Refresh();
                return;
            }

            // Each grid brings its own matcher: the lower "checked & OK" list shows columns
            // the upper one does not - the reason and the date - and typing a reason has to
            // find it.
            view.Filter = candidate =>
                candidate is IScanRow { IsPlaceholder: true } || text.Matches(candidate, query);

            view.Refresh();
        }
    }

    /// <summary>
    /// The second list under a tab, and the controls that move rows into and out of it.
    /// </summary>
    /// <param name="Grid">The lower grid.</param>
    /// <param name="Layout">Everything below the divider, including the button bar.</param>
    /// <param name="MarkButton">Moves picked rows down.</param>
    /// <param name="UndoButton">Moves picked rows back up.</param>
    /// <param name="Label">The count beside the buttons.</param>
    /// <param name="Reason">Why a hit is fine, stored with it.</param>
    /// <param name="List">The decisions on disk.</param>
    private sealed record OkPane(
        DataGrid Grid,
        Panel Layout,
        Button MarkButton,
        Button UndoButton,
        TextBlock Label,
        TextBox Reason,
        IOkList List)
    {
        /// <summary>Gets or sets the three rows of the splitter, for remembering the ratio.</summary>
        public RowDefinitionCollection? Rows { get; set; }

        /// <summary>Gets the caption without its count.</summary>
        public string LabelText { get; init; } = string.Empty;

        /// <summary>Gets the word for an entry the scan no longer returns.</summary>
        public string MissingLabel { get; init; } = string.Empty;

        /// <summary>
        /// Gets what builds the upper grid's "nothing found" line once everything is filed
        /// below, or null when the tab has none.
        /// </summary>
        public Func<IScanRow>? EmptyRow { get; init; }
    }
}
