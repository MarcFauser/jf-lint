#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Http;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// The errors and warnings out of Jellyfin's own log - what the server ran into while
/// building the library, which no API query will tell you.
/// </summary>
/// <remarks>
/// <para>
/// Ported one-for-one from the PowerShell <c>$scanLogScript</c>, deliberately including the
/// details that look arbitrary, because <c>acceptance\check-csharp-log.ps1</c> compared the two
/// row for row until the PowerShell tool was removed on 2026-09-23, and every one of them
/// showed up as a difference: the two spaces before the
/// count, the timestamp cut to the minute, the count sorted as <c>999999 - n</c> so the most
/// frequent message comes first.
/// </para>
/// <para>
/// The collapsing is the point of the whole check. One failed scan writes the same message
/// once per item, so a raw listing is four hundred rows saying one thing. Blanking the
/// variable parts - quoted strings and runs of digits - turns that into one row with a
/// count, and the count is what says whether something happened once or four hundred times.
/// </para>
/// </remarks>
public static class ServerLogScan
{
    // Serilog's default layout: [<timestamp>] [<level>] [<thread>] <source>: <message>
    private static readonly Regex LineRx = new(
        @"^\[(?<ts>[^\]]+)\]\s+\[(?<lvl>ERR|WRN)\]\s+(?<rest>.*)$", RegexOptions.Compiled);

    // Jellyfin quotes paths, so a row can carry one and double-click can open it.
    private static readonly Regex PathRx = new(
        @"""(?<p>(?:/|[A-Za-z]:\\|\\\\)[^""]+)""", RegexOptions.Compiled);

    private static readonly Regex QuotedRx = new(@"""[^""]*""", RegexOptions.Compiled);
    private static readonly Regex DigitsRx = new(@"\d+", RegexOptions.Compiled);

    /// <summary>
    /// Reads the last few days of server log and lists what went wrong in it.
    /// </summary>
    /// <param name="client">The server to ask.</param>
    /// <param name="state">Progress, updated as files are read.</param>
    /// <param name="lang">The window's texts.</param>
    /// <param name="days">How far back to look.</param>
    /// <returns>The findings, grouped into errors and warnings.</returns>
    public static IReadOnlyList<Row> Run(JellyfinClient client, ScanState state, Lang lang, int days)
    {
        var logs = client.GetJson<List<LogFile>>("/System/Logs");

        // Only the server's own logs. The FFmpeg ones are transcode noise and would drown
        // everything worth reading.
        var cutoff = DateTimeOffset.Now.AddDays(-days);
        var wanted = logs
            .Where(f => f.Name.StartsWith("jellyfin", StringComparison.OrdinalIgnoreCase)
                        && f.Name.EndsWith(".log", StringComparison.OrdinalIgnoreCase))
            .Where(f => f.DateModified >= cutoff)
            .OrderByDescending(f => f.DateModified)
            .ToList();

        state.Total = Math.Max(wanted.Count, 1);
        state.Done = 0;
        if (wanted.Count == 0)
        {
            state.Done = 1;
            return new[] { Placeholder(lang.T("TabLogGroupErr", 0), 0, lang) };
        }

        var hits = new List<Hit>();
        foreach (var file in wanted)
        {
            state.Phase = lang.T("TabLogPhase", file.Name);

            string text;
            try
            {
                text = client.GetString("/System/Logs/Log?name=" + Uri.EscapeDataString(file.Name));
            }
            catch (HttpRequestException ex)
            {
                // A file listed a moment ago can be rolled over or gone by now; that costs
                // one file, not the scan. A rejected key is a different thing entirely and
                // must not be swallowed - the result would be wrong rather than short.
                if (JellyfinClient.IsAuthFailure(ex))
                {
                    throw;
                }

                Log.Warn("could not read " + file.Name + ": " + ex.Message);
                state.Advance();
                continue;
            }

            foreach (var raw in text.Split('\n'))
            {
                var line = raw.Length > 0 && raw[^1] == '\r' ? raw[..^1] : raw;

                // The cheap test first. A regex over all 92,000 lines of a 10 MB file costs
                // about a second; this costs almost nothing and rejects 99.9 % of them.
                if (!line.Contains("] [ERR] ", StringComparison.Ordinal)
                    && !line.Contains("] [WRN] ", StringComparison.Ordinal))
                {
                    continue;
                }

                var m = LineRx.Match(line);
                if (!m.Success)
                {
                    continue;
                }

                var rest = m.Groups["rest"].Value;
                var pm = PathRx.Match(rest);
                hits.Add(new Hit(
                    m.Groups["lvl"].Value,
                    m.Groups["ts"].Value,
                    rest,
                    pm.Success ? pm.Groups["p"].Value : string.Empty));
            }

            state.Advance();
        }

        var rows = new List<Row>();
        var groups = hits.GroupBy(
            h => h.Level + "|" + DigitsRx.Replace(QuotedRx.Replace(h.Msg, "\"*\""), "#"),
            StringComparer.OrdinalIgnoreCase);

        foreach (var group in groups)
        {
            // ThenBy on the message, because the timestamp alone does not decide it: two
            // occurrences of one group can carry the SAME stamp - measured 2026-08-24, two
            // "No series found for remote id" lines both at 23:29:13.399 - and then First()
            // returns whichever the log files were read in first. That is stable within one
            // machine and not a property of the data, so the row shown could differ between
            // two installations reading the same logs. Ordinal so it does not depend on the
            // culture either.
            var newest = group
                .OrderByDescending(h => h.Ts, StringComparer.Ordinal)
                .ThenBy(h => h.Msg, StringComparer.Ordinal)
                .First();
            var count = group.Count();

            // Timestamp shortened to the minute: the seconds of one sample out of 400
            // occurrences pretend to a precision that is not there.
            var when = newest.Ts.Length >= 16 ? newest.Ts[..16] : newest.Ts;

            rows.Add(new Row
            {
                Group = string.Empty,
                Series = count > 1
                    ? string.Create(CultureInfo.InvariantCulture, $"{when}  ({count}x)")
                    : when,

                // The newest occurrence verbatim, not the collapsed pattern: the pattern is
                // for grouping, the real line is what one has to act on.
                Finding = newest.Msg,

                // Most frequent first, then newest - a message seen 400 times is the one
                // that broke something.
                SortKey = (999999 - count).ToString("D6", CultureInfo.InvariantCulture) + " " + newest.Ts,
                JellyfinFolder = newest.Path,
                Rank = string.Equals(newest.Level, "ERR", StringComparison.Ordinal) ? 0 : 1,
                IsPlaceholder = false
            });
        }

        var errCount = rows.Count(r => r.Rank == 0);
        var warnCount = rows.Count(r => r.Rank == 1);
        var errTitle = lang.T("TabLogGroupErr", errCount);
        var warnTitle = lang.T("TabLogGroupWarn", warnCount);

        // An empty group still has to appear. "Errors (0)" is an answer; a missing header
        // leaves the reader wondering whether the check ran at all.
        if (errCount == 0) { rows.Add(Placeholder(errTitle, 0, lang)); }
        if (warnCount == 0) { rows.Add(Placeholder(warnTitle, 1, lang)); }

        // The same sentence with the count still open, so this tab's own filter box can turn
        // "Errors (14)" into "Errors (1/14)" - see GroupHeading.
        var errFormat = lang.T("TabLogGroupErr", GroupHeading.CountSlot);
        var warnFormat = lang.T("TabLogGroupWarn", GroupHeading.CountSlot);
        foreach (var row in rows)
        {
            var isError = row.Rank == 0;
            row.Group = isError ? errTitle : warnTitle;
            row.GroupFormat = isError ? errFormat : warnFormat;
            row.GroupTotal = isError ? errCount : warnCount;
        }

        // The message as the third key. Two DIFFERENT messages can share a repeat count and a
        // timestamp to the millisecond - two database errors logged in the same instant did -
        // and the first two keys are exactly that pair, so those rows were tied. OrderBy is
        // stable and would have kept them in encounter order, which is defined but arbitrary;
        // the PowerShell side used an unstable sort and put them the other way round on some
        // runs. Now both sides have a total order and the comparison means something.
        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .ThenBy(r => r.Finding, StringComparer.Ordinal)
            .ToList();
    }

    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Series = string.Empty,
        Finding = lang.T("TabLogEmpty"),
        SortKey = string.Empty,
        JellyfinFolder = string.Empty,
        Rank = rank,
        IsPlaceholder = true
    };

    private sealed record Hit(string Level, string Ts, string Msg, string Path);

    private sealed class LogFile
    {
        public string Name { get; set; } = string.Empty;

        public DateTimeOffset DateModified { get; set; }
    }
}
