#nullable enable

using System;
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
    /// The release folder the row sits in, for the "season" Everything search.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>The folder name, or null when the row has no path.</returns>
    /// <remarks>
    /// It used to be the last part of the path, whatever that was. On every tab whose rows
    /// point at a FILE - duplicates, gone from disk, title is the file name, subtitles - that
    /// is the file, so the button searched one exact file name and found the one file already
    /// on screen. The season is the folder holding it, which is the same folder the series
    /// button picks; the two differ only in that this one is not trimmed to the series.
    /// </remarks>
    public static string? ReleaseFolderName(object? row) => Blank(ReleaseFolder(Path(row)));

    /// <summary>
    /// The series part of a name, for an Everything search.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>The term, or null when the row has no name at all.</returns>
    /// <remarks>
    /// <para>
    /// It is taken from the PATH, not from the name in the row. Everything searches the disk,
    /// and on disk the library is named in release folders, while the row carries whatever
    /// Jellyfin displays - a translated title on most tabs. "Dark Matter - Der Zeitenläufer"
    /// finds nothing at all; <c>Dark.Matter</c> finds every folder of both series.
    /// ARCHITECTURE.md says the same of the PowerShell tool: the term came from the release
    /// folder name. The port swapped the source as well as dropping the trim.
    /// </para>
    /// <para>
    /// Everything up to the first year, <c>Sxx</c> or <c>Exx</c> token is the series; the rest
    /// is the release. Measured over all 25468 episode paths in the library: with year and
    /// <c>Sxx</c> alone, 289 of 774 distinct terms still carried release tags - folders named
    /// <c>Es.war.einmal.der.Mensch.E01.…</c> have no <c>Sxx</c>, and a double episode
    /// <c>S01E01E02</c> did not match either. Taking <c>Exx</c> and repeated episode numbers
    /// as well leaves 21 of 519, and those name no episode at all
    /// (<c>Full.Metal.Panic.Fumoffu.German.…</c>).
    /// </para>
    /// <para>
    /// The dots stay. Everything matches them literally, and the library is named with dots,
    /// so <c>Star.Trek.The.Next.Generation</c> finds the other seasons - which is the point of
    /// the button.
    /// </para>
    /// </remarks>
    public static string? SeriesSearchTerm(object? row)
        => SeriesPart(ReleaseFolder(Path(row))) ?? SeriesPart(SeriesName(row));

    /// <summary>
    /// The release folder a path points into.
    /// </summary>
    /// <param name="path">The row's path, pointing at a file or at a folder.</param>
    /// <returns>The folder name, or null when there is no path.</returns>
    /// <remarks>
    /// <para>
    /// A file name is skipped in favour of its folder: a release like <c>tvs-…-s01e01.mkv</c>
    /// names the group and not the series, while the folder above it does name the series.
    /// A bare season folder (<c>S01</c>, <c>Season 7</c>) is skipped for the same reason -
    /// 74 episodes sit in one, all under a single release folder that has the name.
    /// </para>
    /// <para>
    /// Then it climbs while the folder ABOVE still looks like a release, because a library
    /// with one folder per episode has two of them stacked and the outer one is the season.
    /// Measured: the inner folder of Star Trek TNG yields <c>Star.Trek.TNG</c>, and not one of
    /// the seven season folders on disk is called that - they are all
    /// <c>Star.Trek.The.Next.Generation.TNG.Remastered.Sxx</c>, which is what the outer folder
    /// gives. Same for all ten JAG seasons. The climb stops on its own at the library layout
    /// (<c>1080p</c>, <c>Series</c>): those carry no year or episode token, so they do not
    /// match. The step limit is a belt for a name that does.
    /// </para>
    /// </remarks>
    private static string? ReleaseFolder(string? path)
    {
        if (path is null)
        {
            return null;
        }

        var segments = path.Split(new[] { '/', '\\' }, StringSplitOptions.RemoveEmptyEntries);
        var index = segments.Length - 1;
        if (index < 0)
        {
            return null;
        }

        if (MediaExtensions.Contains(System.IO.Path.GetExtension(segments[index])))
        {
            index--;
        }

        while (index > 0 && SeasonFolder.IsMatch(segments[index]))
        {
            index--;
        }

        if (index < 0)
        {
            return null;
        }

        if (ReleaseCut.IsMatch(segments[index]))
        {
            for (var step = 0; step < 3 && index > 0 && ReleaseCut.IsMatch(segments[index - 1]); step++)
            {
                index--;
            }
        }

        return segments[index];
    }

    /// <summary>Cuts a release name down to its series part.</summary>
    /// <param name="name">The folder or file name.</param>
    /// <returns>The part before the first year or episode token, or the name unchanged.</returns>
    private static string? SeriesPart(string? name)
    {
        if (name is null)
        {
            return null;
        }

        var cut = ReleaseCut.Match(name);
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
        _ => ReleaseFolderName(row)
    };

    /// <summary>Whether a row is a real finding rather than an empty group's placeholder.</summary>
    /// <param name="row">The row.</param>
    /// <returns>True when something can be done with it.</returns>
    public static bool IsActionable(object? row)
        => row is IScanRow scanRow && !scanRow.IsPlaceholder;

    private static string? Blank(string? value)
        => string.IsNullOrWhiteSpace(value) ? null : value;

    private static readonly System.Text.RegularExpressions.Regex ReleaseCut = new(
        @"^(.+?)[.\s_-]+((?:19|20)\d{2}|[Ss]\d{1,2}(?:[Ee]\d{1,3})*|(?:[Ee]\d{1,3})+)(?=[.\s_-]|$)",
        System.Text.RegularExpressions.RegexOptions.CultureInvariant);

    private static readonly System.Text.RegularExpressions.Regex SeasonFolder = new(
        @"^(?:[Ss]eason|[Ss]taffel|[Ss])[\s._-]*\d{1,3}$",
        System.Text.RegularExpressions.RegexOptions.CultureInvariant);

    private static readonly System.Collections.Generic.HashSet<string> MediaExtensions =
        new(StringComparer.OrdinalIgnoreCase)
        {
            ".mkv", ".mp4", ".avi", ".m4v", ".ts", ".m2ts", ".mpg", ".mpeg",
            ".wmv", ".mov", ".flv", ".webm", ".iso"
        };
}
