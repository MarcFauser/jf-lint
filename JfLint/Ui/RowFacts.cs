#nullable enable

using System;
using System.Linq;
using JfLint.Scans;

namespace JfLint.Ui;

/// <summary>
/// The three things the toolbar needs from a row, whatever shape it is.
/// </summary>
/// <remarks>
/// <para>
/// Pattern matching in ONE place rather than three more members on <see cref="IScanRow"/>.
/// The interface says what the window needs from every row - which groups it sits under and
/// whether it is real - and these are things only some rows have: a missing episode has no
/// path because it has no file, an app-log line has no series.
/// </para>
/// <para>
/// Putting them here means a new row type shows up as a missing case in one file rather than
/// as a button that silently does nothing.
/// </para>
/// </remarks>
public static class RowFacts
{
    /// <summary>
    /// The path as Jellyfin stores it, for opening or copying.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>The path, or null when the row has none.</returns>
    /// <remarks>
    /// A missing episode returns null on purpose: there is no file, and the folder worth
    /// opening is its season's, which only the server knows.
    /// </remarks>
    public static string? Path(object? row) => row switch
    {
        Row r => Blank(r.JellyfinFolder),
        UnknownRow u => Blank(u.Path),
        ExtraRow e => Blank(e.Path),
        NoIdRow n => Blank(n.Path),
        MismatchRow m => Blank(m.Path),
        UnassignedRow a => Blank(a.JellyfinFolder),
        _ => null
    };

    /// <summary>
    /// The item id, for building the Jellyfin URL.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>The id, or null.</returns>
    /// <remarks>
    /// A missing episode gives its SEASON's id rather than its own: the episode does not
    /// exist on the server, so its own id would lead to a page that is not there.
    /// </remarks>
    public static string? ItemId(object? row) => row switch
    {
        MissingRow m => Blank(m.SeasonId),
        UnknownRow u => Blank(u.SeriesId),
        NoIdRow n => Blank(n.SeriesId),
        MismatchRow m => Blank(m.SeriesId),
        Row r when r.ItemId.Length > 0 => Blank(r.ItemId),
        Row r when r.Victims.Count > 0 => Blank(r.Victims[0].Id),
        _ => null
    };

    /// <summary>The series or folder name, for an Everything search.</summary>
    /// <param name="row">The row.</param>
    /// <returns>The name, or null.</returns>
    public static string? SeriesName(object? row) => row switch
    {
        Row r => Blank(r.Series),
        MissingRow m => Blank(m.Series),
        UnknownRow u => Blank(u.Series),
        ExtraRow e => Blank(e.Series),
        NoIdRow n => Blank(n.Series),
        MismatchRow m => Blank(m.Series),
        UnassignedRow a => Blank(System.IO.Path.GetFileName(a.Folder.TrimEnd('\\'))),
        _ => null
    };

    /// <summary>
    /// The name of the folder the row points at, for the second Everything search.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>The leaf, or null.</returns>
    public static string? FolderName(object? row)
    {
        var path = Path(row);
        if (path is null)
        {
            return null;
        }

        var leaf = path.TrimEnd('/', '\\').Split('/', '\\').LastOrDefault();
        return Blank(leaf);
    }

    /// <summary>
    /// The series part of a name, for an Everything search.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>The term, or null when the row has no name at all.</returns>
    /// <remarks>
    /// <para>
    /// On the tabs where a row has no provider id, the "series name" IS the release folder -
    /// there is nothing else to call it - so searching for it sent the whole thing:
    /// <c>Star.Trek.The.Next.Generation.TNG.Remastered.S01.German.DD20.DL.FS.1080p.BluRay.x264-TVS</c>,
    /// which finds exactly the one folder already being looked at.
    /// </para>
    /// <para>
    /// Everything up to the first year or <c>Sxx</c> token is the series; the rest is the
    /// release. Same rule as the PowerShell tool's <c>Get-SeriesSearchTerm</c>, and it was
    /// lost in the port - the search has been sending release names ever since.
    /// </para>
    /// <para>
    /// The dots stay. Everything matches them literally, and the library is named with dots,
    /// so <c>Star.Trek.The.Next.Generation</c> finds the other seasons - which is the point of
    /// the button.
    /// </para>
    /// </remarks>
    public static string? SeriesSearchTerm(object? row)
    {
        var name = SeriesName(row);
        if (name is null)
        {
            return null;
        }

        var cut = System.Text.RegularExpressions.Regex.Match(
            name, @"^(.+?)[.\s_-]+((?:19|20)\d{2}|[Ss]\d{1,2}([Ee]\d+)?)(?=[.\s_-]|$)");
        return cut.Success ? cut.Groups[1].Value : name;
    }

    /// <summary>
    /// What to hand Everything when the question is "the season", for a row that has no
    /// folder of its own.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>The term, or null when the row cannot answer.</returns>
    /// <remarks>
    /// A missing episode is the whole point of this: it has no path, so the button used to
    /// be disabled on the one tab where searching the disk matters most - the file may well
    /// be there and simply not in the library. Series plus <c>Sxx</c> is what the PowerShell
    /// tool falls back to as well; the caller prefers the season's real folder when the
    /// server knows one.
    /// </remarks>
    public static string? SeasonName(object? row) => row switch
    {
        MissingRow m => Blank(m.Series) is { } series
            ? string.Create(System.Globalization.CultureInfo.InvariantCulture, $"{series} S{m.Season:D2}")
            : null,
        _ => FolderName(row)
    };

    /// <summary>Whether a row is a real finding rather than an empty group's placeholder.</summary>
    /// <param name="row">The row.</param>
    /// <returns>True when something can be done with it.</returns>
    public static bool IsActionable(object? row)
        => row is IScanRow scanRow && !scanRow.IsPlaceholder;

    private static string? Blank(string? value)
        => string.IsNullOrWhiteSpace(value) ? null : value;
}
