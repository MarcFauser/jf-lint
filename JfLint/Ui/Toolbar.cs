#nullable enable

using System.Collections.Generic;

namespace JfLint.Ui;

/// <summary>
/// What a toolbar button is: a glyph, a label, a tooltip and whether it needs a row.
/// </summary>
/// <param name="Key">Its name, for wiring it up and finding it again.</param>
/// <param name="Glyph">A character from Segoe MDL2 Assets.</param>
/// <param name="LabelKey">Its caption, as a language key.</param>
/// <param name="TipKey">Its tooltip, as a language key.</param>
/// <param name="NeedsRow">Whether it only means anything with a row selected.</param>
public sealed record ToolbarButton(
    string Key, string Glyph, string LabelKey, string TipKey, bool NeedsRow);

/// <summary>
/// The toolbar, as a table.
/// </summary>
/// <remarks>
/// A null entry is a separator. Building the buttons from this rather than writing eight of
/// them out follows the same rule as the tabs, for the same reason: a ninth button added to
/// the XAML but forgotten in the enable-and-disable loop is a button that looks usable and
/// does nothing.
/// </remarks>
public static class Toolbar
{
    /// <summary>Gets the buttons, left to right.</summary>
    /// <remarks>
    /// The glyphs are escapes rather than the characters themselves. They live in Unicode's
    /// private use area, where what is drawn depends entirely on the font - pasted into a
    /// source file they are unreadable, unsearchable, and easy to get wrong with nothing
    /// saying so.
    /// </remarks>
    public static IReadOnlyList<ToolbarButton?> Buttons { get; } =
    [
        new("Refresh", "\uE72C", "ToolbarRefreshAll", "ToolbarRefreshAllTip", false),
        new("RefreshTab", "\uE895", "ToolbarRefreshTab", "ToolbarRefreshTabTip", false),

        // Beside the two refreshes because it is the third way of saying "go and look", and
        // the only one that fetches what the start deliberately left out. It needs no row and
        // greys itself out when there is nothing outstanding - which is every run that was not
        // started with --skip-slow-tabs, so most people will never see it enabled.
        new("LoadSlow", "\uE896", "ToolbarLoadSlow", "ToolbarLoadSlowTip", false),
        null,
        new("OpenFolder", "\uE838", "ToolbarOpenFolder", "ToolbarOpenFolder", true),
        new("CopyFolder", "\uE8C8", "ToolbarCopyFolder", "ToolbarCopyFolder", true),
        null,
        new("OpenUrl", "\uE774", "ToolbarOpenUrl", "ToolbarOpenUrlTip", true),
        new("CopyUrl", "\uE71B", "ToolbarCopyUrl", "ToolbarCopyUrlTip", true),
        null,
        new("EverythingSeries", "\uE721", "ToolbarEverythingSeries", "ToolbarEverythingSeriesTip", true),
        new("EverythingSeason", "\uE721", "ToolbarEverythingSeason", "ToolbarEverythingSeasonTip", true),
        null,

        // Last of the actions, and on its own. It is the only button here that changes
        // anything.
        new("Remove", "\uE74D", "ToolbarRemove", "ToolbarRemoveTip", true),
        null,

        // Further still from the rest, because it is the only one that touches the SERVER
        // rather than the library - and because somebody may be watching. It needs no row,
        // and what it asks first is who is on.
        new("Restart", "\uE777", "ToolbarRestart", "ToolbarRestartTip", false)
    ];

    /// <summary>Gets the buttons that sit at the far right, after the zoom.</summary>
    /// <remarks>
    /// A view control, not an action: it changes how the window looks and means the same
    /// thing with nothing selected, so it belongs with the zoom rather than among the things
    /// that act on a row. Kept in its own list so the two groups cannot drift into each
    /// other - the loop that builds the left-hand group would otherwise have to know where
    /// to stop.
    /// </remarks>
    public static IReadOnlyList<ToolbarButton> RightHandButtons { get; } =
    [
        new("TabStrip", "\uE700", "ToolbarTabStrip", "ToolbarTabStripTip", false)
    ];
}
