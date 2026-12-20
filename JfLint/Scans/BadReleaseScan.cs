#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Entries whose release is a recording of a screening - CAM, TS, TC, SCR and the like.
/// </summary>
/// <remarks>
/// <para>
/// The tag is the ONLY reliable signal, and that is a measurement rather than a preference.
/// Measured on this library on 2026-08-25 against the four known bad releases: they sit at
/// 3.59, 3.77, 8.46 and 9.59 Mbit, while the median of all 1080p films is 10.59 and the tenth
/// percentile 5.72. Two of the four are ABOVE the tenth percentile and one is near the median,
/// so a bitrate rule would miss half of them - and the fifteen weakest 1080p files are all
/// perfectly good films (Contagion, Bright, Insidious), so it would report them instead.
/// </para>
/// <para>
/// Resolution fares no better. Above 2016 not one film in this library is under 1280 pixels
/// wide, so the rule finds nothing; below it the list is 24 Barbie DVD rips, which are the
/// textbook case of "that is all there ever was". And the widths 1912, 1916 and 1918 are 1080p
/// with the black bars cropped, so any threshold at 1920 reports a hundred non-findings. That
/// is why this check does not look at <c>MediaStreams</c> at all.
/// </para>
/// <para>
/// No age gate either, and for the same reason the user gave for wanting one: a DVD rip of a
/// 2003 film is fine because nothing better existed, but a CAM is a recording made in a cinema
/// and is never the best that existed. The year is shown and sorts the list; it does not decide
/// membership.
/// </para>
/// <para>
/// What it cannot tell, and the tab says so: a release can be re-tagged or untagged. A bad rip
/// whose folder was renamed to look clean is invisible here, and nothing in the file's metadata
/// gives it away - see the bitrate figures above.
/// </para>
/// <para>
/// Two tokens were rejected after being measured, and they are named here so nobody adds them
/// back by feel. <c>LiNE</c> looks like the obvious companion to <c>LD</c> and matched two
/// films, both false: <em>High Lane</em> and <em>Horizon Line</em>, where the word is part of
/// the TITLE. <c>DUBBED</c> matched 51, which is the ordinary German release and not a finding.
/// </para>
/// <para>
/// The <c>LiNE</c> case is worth one more sentence, because it says what the delimiter boundary
/// can and cannot do. One of those two files is <c>sow-high.line.1080p.mkv</c> - the word sits
/// between two dots, so it IS a properly delimited token and the boundary rule passes it
/// happily. Measured by putting <c>LINE</c> back in the list on 2026-08-25: both films were
/// reported. A boundary keeps a token from matching inside a WORD; nothing but leaving the
/// token out keeps it from matching a word that is really there.
/// </para>
/// </remarks>
public static class BadReleaseScan
{
    /// <summary>The picture came from a camera pointed at a screen, or from a preview disc.</summary>
    /// <remarks>
    /// Every one of these was measured against all 27,766 movies and episodes of this library
    /// on 2026-08-25: <c>TS</c> matched three and <c>TELESYNC</c> one, all four genuine, and the
    /// remaining seventeen matched nothing at all. A token that has never been tested against
    /// the library does not belong in this list - the two that were nearly added by feel,
    /// <c>LiNE</c> and <c>DUBBED</c>, are in the rejected list below for exactly that reason.
    /// </remarks>
    private static readonly string[] PictureTags =
    [
        "CAM", "CAMRIP", "HDCAM", "HQCAM", "NEWCAM",
        "TS", "HDTS", "TELESYNC", "PDVD", "PREDVD",
        "TC", "HDTC", "TELECINE",
        "SCR", "SCREENER", "DVDSCR", "BDSCR", "WEBSCR", "VHSSCR",
        "WORKPRINT", "WP",
        "R5", "R6"
    ];

    /// <summary>The German audio was recorded in a cinema rather than dubbed in a studio.</summary>
    /// <remarks>
    /// <c>LD</c> is Line Dubbed - audio off the cinema's own feed - and <c>MD</c> is Mic Dubbed,
    /// a microphone in the room. Measured: five and three hits, all genuine, and five of those
    /// eight carry no picture tag at all, so dropping this group would lose them. Both are two
    /// letters and therefore the sort of token that needs the delimiter boundary below.
    /// </remarks>
    private static readonly string[] AudioTags = ["LD", "MD", "MICDUBBED"];

    /// <summary>
    /// Only these are stripped before matching, and that is what keeps <c>.ts</c> out.
    /// </summary>
    /// <remarks>
    /// Two films are stored as MPEG transport streams - <c>Cherry.2000.1987…h264-msd.ts</c> and
    /// <c>Wing.Commander.1999…h264-msd.ts</c>, both HDTV recordings - and the extension made them
    /// look like telesyncs. Cutting at the LAST DOT instead would be worse than useless: a movie
    /// whose Path is its folder would lose its final segment, so
    /// <c>Oppenheimer.2023.TS.LD.German.1080p.x264-PsO</c> would silently shed <c>x264-PsO</c>,
    /// and a folder like <c>…S13.German.DL.1080p.BluRay.x264-MIX</c> would shed its group too.
    /// Only a known video extension is removed.
    /// </remarks>
    private static readonly Regex VideoExtension = new(
        @"\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg|iso|divx|ogm|asf)$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex Picture = Build(PictureTags);

    private static readonly Regex Audio = Build(AudioTags);

    /// <summary>
    /// Lists every movie and episode whose name carries a bad-source tag.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per entry, picture tags first, newest first within a group.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // One query for both types: the tag sits in the name either way, and asking twice for
        // what one pass answers would double a request that already returns 27,000 rows.
        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Movie,Episode" +
                "&Fields=Path,ProductionYear&EnableImages=false&Limit=200000" +
                JellyfinClient.NoBoxSetCollapse)
            .Items;

        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var rows = new List<Row>();
        foreach (var item in items)
        {
            state.Advance();

            if (string.IsNullOrEmpty(item.Path)) { continue; }

            var haystack = Haystack(item.Path);
            var picture = Hits(Picture, haystack);
            var audio = Hits(Audio, haystack);
            if (picture.Count == 0 && audio.Count == 0) { continue; }

            // An entry can carry both - Oppenheimer is TS AND LD - and it is one entry, so it
            // gets one row under the worse heading with every tag named in the finding.
            var severe = picture.Count > 0;
            var year = item.ProductionYear;

            rows.Add(new Row
            {
                ItemId = item.Id ?? string.Empty,
                Series = item.SeriesName ?? item.Name ?? string.Empty,
                // One wording for both groups on purpose: the GROUP heading says what kind of
                // damage it is, so repeating it per row only cost the column its width - the
                // finding was cut off mid-sentence in the first render. The row carries the
                // evidence instead: which tags, and the year that orders the list.
                Finding = lang.T(
                    "TabBadReleaseFinding",
                    string.Join(", ", picture.Concat(audio)),
                    year is { } y ? y.ToString(CultureInfo.InvariantCulture) : lang.T("TabBadReleaseNoYear")),
                JellyfinFolder = item.Path,
                Rank = severe ? 0 : 1,

                // Newest first: a recent film is the one most likely to have a better release
                // by now, which is the whole reason to look at this list. Entries without a
                // year sort to the top rather than the bottom - Oppenheimer is one of them, and
                // burying the worst hit under everything else would be an odd choice.
                SortKey = (9999 - (year ?? 9999)).ToString("D4", CultureInfo.InvariantCulture)
                          + " " + (item.SeriesName ?? item.Name ?? string.Empty)
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>Where the tags can be, with nothing that could fake one.</summary>
    /// <param name="path">The item's path.</param>
    /// <returns>Parent folder and file stem, separated by a pipe.</returns>
    /// <remarks>
    /// Both halves, because this library keeps the tag in either. The four bad releases carry
    /// it in the FOLDER (<c>Oppenheimer.2023.TS.LD…-PsO</c>) while the file inside is
    /// <c>pso-oppenheimer-ts-1080p.mkv</c>; measured the other way round, only about 940 of
    /// 2,352 films carry any release tag in the file name at all. The pipe is a separator no
    /// path contains, so a tag cannot be invented across the join.
    /// </remarks>
    private static string Haystack(string path)
    {
        var windows = path.Replace('/', '\\');

        var leaf = windows[(windows.LastIndexOf('\\', StringComparison.Ordinal) + 1)..];
        var extension = VideoExtension.Match(leaf);
        if (extension.Success) { leaf = leaf[..extension.Index]; }

        var cut = windows.LastIndexOf('\\', StringComparison.Ordinal);
        var parent = cut <= 0 ? string.Empty : windows[..cut];
        var parentLeaf = parent[(parent.LastIndexOf('\\', StringComparison.Ordinal) + 1)..];

        return parentLeaf + "|" + leaf;
    }

    /// <summary>Every distinct tag of one kind, in the order the list names them.</summary>
    /// <param name="pattern">The alternation for that kind.</param>
    /// <param name="haystack">Folder and file stem.</param>
    /// <returns>The tags found, upper case, without repeats.</returns>
    private static List<string> Hits(Regex pattern, string haystack)
        => pattern.Matches(haystack)
            .Select(m => m.Groups[1].Value.ToUpperInvariant())
            .Distinct(StringComparer.Ordinal)
            .ToList();

    /// <summary>Builds the alternation, bounded by the separators a scene name uses.</summary>
    /// <param name="tags">The tokens.</param>
    /// <returns>A compiled, case-insensitive pattern.</returns>
    /// <remarks>
    /// The boundary is the whole point. Without it <c>CAM</c> matches <em>Camelot</em>,
    /// <c>TS</c> matches <em>Ghosts</em>, and <c>MD</c> matches anything. A word boundary would
    /// not do either, because <c>\b</c> treats a digit as a word character and <c>R5</c> would
    /// then match inside <c>1080p.R5x264</c>-style names. Longest first, so <c>TELESYNC</c> is
    /// reported rather than the <c>TS</c> inside it.
    /// </remarks>
    private static Regex Build(string[] tags) => new(
        @"(?<=^|[.\-_ \[\(|])("
        + string.Join("|", tags.OrderByDescending(t => t.Length).Select(Regex.Escape))
        + @")(?=$|[.\-_ \]\)|])",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        var titles = new[]
        {
            lang.T("TabBadReleaseGroupPicture", rows.Count(r => r.Rank == 0)),
            lang.T("TabBadReleaseGroupAudio", rows.Count(r => r.Rank == 1))
        };

        var formats = new[]
        {
            lang.T("TabBadReleaseGroupPicture", GroupHeading.CountSlot),
            lang.T("TabBadReleaseGroupAudio", GroupHeading.CountSlot)
        };

        var totals = new int[titles.Length];
        for (var rank = 0; rank < titles.Length; rank++)
        {
            totals[rank] = rows.Count(r => r.Rank == rank);
            if (totals[rank] == 0) { rows.Add(Placeholder(titles[rank], rank, lang)); }
        }

        foreach (var row in rows)
        {
            row.Group = titles[row.Rank];
            row.GroupFormat = formats[row.Rank];
            row.GroupTotal = totals[row.Rank];
        }

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .Cast<IScanRow>()
            .ToList();
    }

    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Finding = lang.T("TabBadReleaseEmpty"),
        Rank = rank,
        IsPlaceholder = true
    };

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? SeriesName { get; set; }

        public string? Path { get; set; }

        public int? ProductionYear { get; set; }
    }
}
