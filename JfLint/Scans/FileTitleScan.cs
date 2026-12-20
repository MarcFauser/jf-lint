#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Entries whose title is really just the name of the file or folder they came from.
/// </summary>
/// <remarks>
/// <para>
/// A title like <c>Trio.mit.vier.Faeusten.S02E01.Unheilvoller.Besuch</c> is what is left when
/// nothing better was found - the release name, shown to everybody who opens the library. It
/// usually means the match failed, but not always: measured here, 83 of them carry provider
/// ids and are simply named badly.
/// </para>
/// <para>
/// <b>Why this is not the "no provider id" tab with more item types.</b> Measured on 44,288
/// entries: extending that check to seasons and episodes would add 2,083 rows, of which
/// 1,464 are perfectly fine - "Season 1", "Ein mörderisches Spiel". An episode or a season
/// without an id of its own is the normal case, not a finding, so the extension would bury
/// the 619 real ones. And it would still miss the 83 that have ids.
/// </para>
/// </remarks>
public static class FileTitleScan
{
    /// <summary>
    /// What a release name carries and a title does not: a resolution, a source, a codec, a
    /// language tag, an episode code or a group suffix.
    /// </summary>
    /// <remarks>
    /// One of the three facts that can clear a dotted name. It is not enough on its own -
    /// <c>DuckTales.Neues.aus.Entenhausen</c> carries none of this and is still a file name,
    /// measured 114 such rows here - which is why it only counts together with the other two.
    /// </remarks>
    private static readonly Regex Evidence = new(
        // 4k alongside the p-resolutions: the plugin side spotted that a name whose only
        // release marker is "4k" would be exonerated, measured it as zero rows on this
        // library, and deliberately did NOT add it on their side - a unilateral change would
        // break the three-way agreement that makes the number 837 mean anything. Added here
        // first, for them to port in the same shape.
        @"(^|[.\-_])(\d{3,4}p|4k|[xh]\.?26[45]|HEVC|AVC|BluRay|BDRip|WEB|WEBRip|WEB-?DL|HDTV|DVDRip|REMUX|UHD)([.\-_]|$)"
        + @"|(^|[.\-_])(German|English|Deutsch|MULTi|DL|AC3|DTS|EAC3|DDP?5|TrueHD|Atmos|HDR|DV|SDR)([.\-_]|$)"
        + @"|(^|[.\-_])(iNTERNAL|REPACK|PROPER|UNRATED|EXTENDED|COMPLETE|UNCUT|ANiME|RETAIL)([.\-_]|$)"
        + @"|S\d{1,2}E\d{1,3}|(^|[.\-_])E\d{2,4}([.\-_]|$)|(^|[.\-_])OVA\d*([.\-_]|$)|-[A-Za-z0-9]{2,}$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// <summary>
    /// The characters at which Jellyfin cuts a file name short when it has no better title.
    /// </summary>
    /// <remarks>
    /// Copied, not reasoned: the separator class of the first <c>CleanStrings</c> pattern,
    /// <c>[ _\,\.\(\)\[\]\-]</c>, in <c>Emby.Naming/Common/NamingOptions.cs</c> line 154 at tag
    /// <c>v12.1</c> - line 152 is only <c>CleanStrings =</c>. See <see cref="StartsTheLeaf"/>.
    /// </remarks>
    private static readonly char[] CutAt = [' ', '_', ',', '.', '(', ')', '[', ']', '-'];

    /// <summary>
    /// Whether a name carries release evidence.
    /// </summary>
    /// <param name="name">The title to judge.</param>
    /// <returns>True when it does.</returns>
    /// <remarks>
    /// Exposed for one reason: the plugin runs a hand-ported copy of this pattern, and a
    /// library where a token happens to occur nowhere cannot tell a correct port from a
    /// missing one. <c>acceptance/check-evidence.ps1</c> puts fourteen invented names through
    /// it, which is the only way the agreement on a token like <c>4k</c> can be shown at all -
    /// not one of the 44,288 real titles here carries it.
    /// </remarks>
    internal static bool HasReleaseEvidence(string name) => Evidence.IsMatch(name);

    /// <summary>
    /// Lists every entry whose title looks like a file name.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>The findings, grouped by whether the entry was identified at all.</returns>
    /// <remarks>
    /// No user context: a series merged from several release folders shows one entry per
    /// folder that way, and it is exactly the badly named folder that matters here.
    /// </remarks>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // The plugin answers this in 490 KB and 2.5 s where the walk below costs 38.7 MB and
        // 15 s - measured on the same library, same 837 rows. Both sides run the same
        // predicate: the plugin took it verbatim rather than reconstructing it, and the two
        // agree row for row, which is the only reason the fast route can be trusted to
        // REPLACE this one rather than merely precede it.
        var fallbacks = new List<ScanFallback>();
        var fromPlugin = PluginRoute.Fetch<TitleFinding>(
            context.Session.Client, "FileNameTitle", context.Options.FirstStage, fallbacks);
        state.Fallbacks = fallbacks;
        if (fromPlugin is not null)
        {
            state.Total = 1;
            state.Done = 1;
            return Finish(FromPlugin(fromPlugin, lang), lang);
        }

        return Finish(FromWalk(context, lang, state), lang);
    }

    /// <summary>Turns the plugin's answer into rows.</summary>
    /// <param name="found">What the route returned.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, ungrouped.</returns>
    private static List<Row> FromPlugin(List<TitleFinding> found, Lang lang)
        => found.Select(f => new Row
        {
            ItemId = f.ItemId ?? string.Empty,
            Series = f.Name ?? string.Empty,
            Finding = lang.T("TabFileTitleFinding", Kind(lang, f.ItemType)),
            JellyfinFolder = f.Path ?? string.Empty,
            Rank = f.HasProviderIds == true ? 1 : 0,
            SortKey = (f.ItemType ?? string.Empty) + " " + (f.Name ?? string.Empty)
        }).ToList();

    /// <summary>
    /// The same finding computed here, for a server without the plugin.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <param name="lang">The window's texts.</param>
    /// <param name="state">Where to report progress.</param>
    /// <returns>The rows, ungrouped.</returns>
    private static List<Row> FromWalk(ScanContext context, Lang lang, ScanState state)
    {
        state.Phase = lang.T("TabFileTitlePhaseFetch");

        // EnableImages=false halves it: 68.8 MB and 26 s against 38.7 MB and 15 s, measured
        // three times each. Even so this is the one check that has to look at every episode
        // in the library, which is why the tab has a button rather than running at startup.
        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Series,Season,Episode,Movie"
                + "&Fields=Path,ProviderIds&EnableImages=false&Limit=200000"
                + JellyfinClient.NoBoxSetCollapse)
            .Items
            .Where(i => !string.IsNullOrWhiteSpace(i.Name))
            .ToList();

        state.Phase = lang.T("TabFileTitlePhaseJudge");
        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var rows = new List<Row>();
        foreach (var item in items)
        {
            state.Advance();

            var name = item.Name!;
            var leaf = Leaf(item.Path);

            // The same notion of "identified" the no-provider-id tab uses, and for the same
            // reason: TvdbSlug and TmdbCollection come along for the ride with a real id and
            // say nothing on their own. Measured, it changes nothing on this library - not
            // one entry carries only those - but two checks that mean different things by
            // the same word will disagree the day one does.
            var identified = item.ProviderIds is not null
                             && item.ProviderIds.Keys.Any(NoProviderIdScan.RealIds.Contains);

            // Half A, unless all three exonerating facts hold at once - see Cleared.
            // Halves B and C only for an entry nothing identified: "the title is the file name"
            // is also what a WELL kept library looks like, and there it means nothing.
            var dotted = LooksLikeAFileName(name) && !Cleared(name, item.Path, leaf, identified);
            var named = IsNamedAfterItsFile(name, leaf, identified);
            if (!dotted && !named)
            {
                continue;
            }

            rows.Add(new Row
            {
                ItemId = item.Id ?? string.Empty,
                Series = name,
                Finding = lang.T("TabFileTitleFinding", Kind(lang, item.Type)),
                JellyfinFolder = item.Path ?? string.Empty,
                Rank = identified ? 1 : 0,
                SortKey = (item.Type ?? string.Empty) + " " + name
            });
        }

        return rows;
    }

    /// <summary>
    /// Whether a title is a dotted release name rather than a title.
    /// </summary>
    /// <param name="name">The title.</param>
    /// <returns>True when it reads as a file name.</returns>
    /// <remarks>
    /// Three things together, and the third is the one that matters: dots, at least three
    /// pieces that are WORDS, and no spaces anywhere.
    /// <para>
    /// Counting dots alone does not work, and the reason is a whole family of real titles:
    /// an acronym has single letters between its dots. Measured here, "more than three dots"
    /// catches 37 of them - <c>S.W.A.T.</c> three times over, <c>C.R.E.A.M.</c>,
    /// <c>P.A.T.R.I.C.I.A.</c>, <c>Codename U.N.C.L.E.</c> - while missing 66 file-name
    /// titles that happen to have fewer dots. Requiring pieces of two characters or more
    /// excludes every one of the acronyms by construction.
    /// </para>
    /// <para>
    /// Hyphens count too, and that half needs one condition the dotted half does not. A
    /// hyphen-separated release name - <c>tvr-lots-s02e01</c>, <c>tmsf-highscore-s01e01</c> -
    /// carries no dots at all and was invisible here until 2026-09-03; the plugin side found
    /// it while checking whether this tab already covered four misfiled documentary seasons,
    /// and it did not: 16 of 22, one whole folder missing.
    /// </para>
    /// <para>
    /// On hyphens alone the rule is too coarse. Measured over 44,528 titles it adds 85 rows,
    /// and 19 of them are real German episode titles: <c>Gute-Nacht-Geschichten</c>,
    /// <c>Kopf-An-Kopf-Rennen</c>, <c>Papier-Blüten-Träume</c>. What separates the two sets
    /// without exception is CASE - a German compound is capitalised, a scene release is not.
    /// With the lower-case condition the same measurement gives 66 rows and every one of them
    /// is a release name (<c>tvr</c> 36, <c>tvp</c> 14, <c>ver</c> 7, <c>tmsf</c> 6, plus
    /// <c>rsg</c> and <c>tvs</c>), the 19 titles are gone, and the 173 dotted findings are
    /// untouched. The one borderline row, <c>eps3.0_power-saver-mode.h</c>, is Mr. Robot -
    /// already the case <see cref="Cleared"/> exists for.
    /// </para>
    /// <para>
    /// Deliberately case-sensitive on this half only. The dotted half must not be: a dotted
    /// release name is usually capitalised (<c>Mr.Robot.S03E02.German…</c>), so the same
    /// condition there would empty the tab.
    /// </para>
    /// <para>
    /// The case test stops at the first dot. Some groups name their files
    /// <c>group-show-s01e04.Title</c>: the release part is hyphenated and lower case, the episode
    /// title sits behind a dot and is capitalised. With a one-word title the name has a single
    /// dot, so the dotted half does not see it, and the hyphen half used to test the WHOLE name
    /// and lost it to the title's capital letter. Storage Wars Canada showed it on 2026-09-23: 22
    /// of 36 such episodes found, the 14 with a one-word title (<c>…s01e04.Ueberlistet</c>) not.
    /// Measured over 45,779 titles, stopping at the dot adds 12 rows and every one is a release
    /// name (<c>tvp-lucifer-s01e01.Pilot</c>, <c>tvr-divorce-s02e04.Ohio</c>) - no season, and
    /// nothing lost. The 14 are not among them only because they had been retitled by then. A
    /// German compound is capitalised BEFORE any dot, so it stays out as before.
    /// </para>
    /// </remarks>
    internal static bool LooksLikeAFileName(string name)
    {
        if (name.Contains(' ', StringComparison.Ordinal))
        {
            return false;
        }

        // Dots OR hyphens, and the hyphen half additionally demands lower case up to the first
        // dot - see the remarks above for why that one extra condition is what makes it usable,
        // and why it stops at the dot.
        return Separated(name, '.')
               || (Separated(name, '-') && !name.Split('.')[0].Any(char.IsUpper));
    }

    /// <summary>
    /// Whether a name falls apart into release-name pieces on one separator.
    /// </summary>
    /// <param name="name">The title.</param>
    /// <param name="separator">The character to split on.</param>
    /// <returns>True for two or more separators and three or more pieces that are words.</returns>
    private static bool Separated(string name, char separator)
    {
        var count = name.Length - name.Replace(separator.ToString(), string.Empty, StringComparison.Ordinal).Length;
        if (count < 2)
        {
            return false;
        }

        return name.Split(separator).Count(piece => piece.Length >= 2) >= 3;
    }

    /// <summary>
    /// Whether a dotted name is a real title after all.
    /// </summary>
    /// <param name="name">The title.</param>
    /// <param name="path">Where the item is.</param>
    /// <param name="leaf">The last part of that path.</param>
    /// <param name="identified">Whether the item carries provider ids.</param>
    /// <returns>True when the finding should be dropped.</returns>
    /// <remarks>
    /// <para>
    /// Three facts together, and only together: the item was identified, its name carries no
    /// release evidence, and neither its file nor its folder carries that name. All three
    /// hold for <i>Mr. Robot</i>, whose official episode titles are file names on purpose -
    /// <c>eps3.1_undo.gz</c>, full provider ids, sitting in
    /// <c>Mr.Robot.S03E02.German.AC3.DL.1080p.BluRay.x265-FuN.mkv</c>. A title cannot have
    /// been taken from a file it does not resemble.
    /// </para>
    /// <para>
    /// Each fact alone would cost real findings, measured on 44,288 entries: requiring
    /// release evidence drops 114 rows including <c>DuckTales.Neues.aus.Entenhausen</c>;
    /// requiring the file to carry the name drops 128, most of them films whose FOLDER is the
    /// release and whose file is called something else entirely
    /// (<c>Starfire.aka.Solar.Crisis.1990…</c> in <c>bhd-starf-720p.mkv</c>). Together they
    /// remove 37 rows, and all 37 are the two families this exists for.
    /// </para>
    /// </remarks>
    private static bool Cleared(string name, string? path, string leaf, bool identified)
    {
        if (!identified || Evidence.IsMatch(name))
        {
            return false;
        }

        // The folder as well as the file: a film's path is the video file, and the release
        // name usually sits on the folder above it.
        var parent = Leaf(Parent(path));
        return !leaf.StartsWith(name, StringComparison.OrdinalIgnoreCase)
               && !parent.StartsWith(name, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>Whether the title is simply the file or folder it came from.</summary>
    /// <param name="name">The title.</param>
    /// <param name="leaf">The last part of its path.</param>
    /// <returns>True when they are the same, with or without the extension.</returns>
    /// <remarks>
    /// The dotted rule misses these: <c>S01E00 - Bonus (english)</c> has spaces and one dot
    /// and is still nothing but the file name. Measured, 66 entries only this half finds.
    /// </remarks>
    private static bool IsTheLeaf(string name, string leaf)
    {
        if (string.IsNullOrEmpty(leaf))
        {
            return false;
        }

        var dot = leaf.LastIndexOf('.', StringComparison.Ordinal);
        var bare = dot > 0 ? leaf[..dot] : leaf;
        return string.Equals(name, leaf, StringComparison.OrdinalIgnoreCase)
               || string.Equals(name, bare, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>
    /// Whether an unidentified entry's title was taken from its file or folder name.
    /// </summary>
    /// <param name="name">The title.</param>
    /// <param name="leaf">The last part of its path.</param>
    /// <param name="identified">Whether the item carries provider ids.</param>
    /// <returns>True when the title is the leaf, or the start of it.</returns>
    /// <remarks>
    /// Halves B and C behind the one condition they share: nothing identified the entry. For an
    /// identified one both describe a well kept library - measured on 2026-09-24, 727 identified
    /// entries have a title that starts their file name (<c>A Quiet Place</c> in
    /// <c>A Quiet Place (2018).mkv</c>), and not one of them is a finding. One method rather than
    /// two conditions in the caller so the acceptance check and the plugin's port can hold the
    /// whole rule, gate included, against the same vectors.
    /// </remarks>
    internal static bool IsNamedAfterItsFile(string name, string leaf, bool identified)
        => !identified && (IsTheLeaf(name, leaf) || StartsTheLeaf(name, leaf));

    /// <summary>Whether the title is the start of its file or folder name.</summary>
    /// <param name="name">The title.</param>
    /// <param name="leaf">The last part of its path.</param>
    /// <returns>True when the leaf begins with the title and goes on at one of Jellyfin's cuts.</returns>
    /// <remarks>
    /// <para>
    /// Half C. When nothing matches, Jellyfin does not show the whole file name: its first
    /// <c>CleanStrings</c> pattern cuts it before the first release marker - a resolution, a
    /// source, a language, a codec. <c>black-1080p.divorce.s01e01.Der.Scheidungswunsch.mkv</c>
    /// becomes <c>black</c>, the group's prefix; <c>Futurama.1999.S08E11.German…</c> becomes
    /// <c>Futurama</c>, the series name. Neither has the shape of a file name, so half A cannot
    /// see them, and neither is the whole leaf, so half B cannot either. Divorce showed it on
    /// 2026-09-24: its second and third seasons were in this tab, the nine episodes of the first,
    /// all called "black", were not.
    /// </para>
    /// <para>
    /// Measured the same day over 45,838 entries: 55 rows neither half found, every one an
    /// unidentified episode - Disenchantment 20, Futurama 29, Archer 3, Time 2, Detectorists 1 -
    /// and not one series, season or film. The leaf has to go on at one of <see cref="CutAt"/>:
    /// <c>Time</c> is not what Jellyfin makes of <c>Timeless.S01E01…</c>.
    /// </para>
    /// <para>
    /// Four of the six <c>CleanStrings</c> patterns (lines 154-159 at <c>v12.1</c>) end at one of
    /// those characters: 154, 155, 158 and 159. The other two are left out on purpose: 156 cuts
    /// before an episode range (<c>E01-E02</c>) at ANY non-word character, 157 drops a leading
    /// <c>[group]</c>, so the title comes from the middle of the leaf. Measured 2026-09-24 over the
    /// 122 unidentified entries the tab does not find: none of either shape, with the same query
    /// finding the 77 of half B and C. The plugin session raised both while reviewing its port.
    /// </para>
    /// </remarks>
    private static bool StartsTheLeaf(string name, string leaf)
        => leaf.Length > name.Length
           && leaf.StartsWith(name, StringComparison.OrdinalIgnoreCase)
           && Array.IndexOf(CutAt, leaf[name.Length]) >= 0;

    private static string Leaf(string? path)
        => string.IsNullOrEmpty(path)
            ? string.Empty
            : path.TrimEnd('/', '\\').Split('/', '\\').LastOrDefault() ?? string.Empty;

    /// <summary>The folder a path sits in, or empty.</summary>
    /// <param name="path">The path.</param>
    /// <returns>Everything before the last separator.</returns>
    private static string Parent(string? path)
    {
        if (string.IsNullOrEmpty(path))
        {
            return string.Empty;
        }

        var trimmed = path.TrimEnd('/', '\\');
        var cut = trimmed.LastIndexOfAny(['/', '\\']);
        return cut > 0 ? trimmed[..cut] : string.Empty;
    }

    private static string Kind(Lang lang, string? type) => type switch
    {
        "Series" => lang.T("KindSeries"),
        "Movie" => lang.T("KindMovie"),
        "Season" => lang.T("KindSeason"),
        "Episode" => lang.T("KindEpisode"),
        _ => type ?? string.Empty
    };

    /// <summary>
    /// Labels the two groups and keeps an empty one visible.
    /// </summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The sorted rows.</returns>
    /// <remarks>
    /// Split by whether the entry has an id at all, because the two want different repairs:
    /// without one the MATCH failed and the folder or an NFO has to say what this is; with
    /// one only the name is wrong, and a rename or a title in the NFO settles it.
    /// <para>
    /// Both groups always show, even empty, for the same reason the gone-from-disk tab does
    /// it: a group that is simply absent looks exactly like a check that was never made.
    /// </para>
    /// </remarks>
    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        var lost = rows.Count(r => r.Rank == 0);
        var named = rows.Count(r => r.Rank == 1);
        var lostTitle = lang.T("TabFileTitleGroupNoId", lost);
        var namedTitle = lang.T("TabFileTitleGroupHasId", named);

        if (lost == 0) { rows.Add(Placeholder(lostTitle, 0, lang)); }
        if (named == 0) { rows.Add(Placeholder(namedTitle, 1, lang)); }

        // The same sentence with the count still open, so a search can redraw the heading as
        // "(2/753)" - see GroupHeading.
        var lostFormat = lang.T("TabFileTitleGroupNoId", GroupHeading.CountSlot);
        var namedFormat = lang.T("TabFileTitleGroupHasId", GroupHeading.CountSlot);
        foreach (var row in rows)
        {
            var isLost = row.Rank == 0;
            row.Group = isLost ? lostTitle : namedTitle;
            row.GroupFormat = isLost ? lostFormat : namedFormat;
            row.GroupTotal = isLost ? lost : named;
        }

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.CurrentCultureIgnoreCase)
            .Cast<IScanRow>()
            .ToList();
    }

    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Finding = lang.T("TabFileTitleEmpty"),
        Rank = rank,
        IsPlaceholder = true
    };

    /// <summary>One finding from the plugin's own route.</summary>
    /// <remarks>
    /// The shared <c>LayoutFindingDto</c>, of which this kind fills six members. Every
    /// declared member is present on every row - the plugin carries
    /// <c>JsonIgnoreCondition.Never</c> on all of them - so unlike the rest of Jellyfin's
    /// API, where a null field is simply absent, reading one of these never surprises.
    /// <para>
    /// <c>Reasons</c> is read but not shown yet: it says which half of the rule matched, and
    /// 273 of the 837 rows here satisfy both. Kept in the type so the next person to want a
    /// column has it rather than a fresh round trip.
    /// </para>
    /// </remarks>
    private sealed class TitleFinding
    {
        public string? ItemId { get; set; }

        public string? ItemType { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public IReadOnlyList<string>? Reasons { get; set; }

        public bool? HasProviderIds { get; set; }
    }

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public string? Type { get; set; }

        public Dictionary<string, string>? ProviderIds { get; set; }
    }
}
