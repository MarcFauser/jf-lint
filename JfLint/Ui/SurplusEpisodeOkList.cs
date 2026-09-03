#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;

namespace JfLint.Ui;

/// <summary>
/// The "counted differently on purpose" list of the surplus-episode tab.
/// </summary>
/// <remarks>
/// <para>
/// The third list, and the reason the tab needs one is 83 of its 192 rows: the Star Trek
/// Voyager bonus material numbered into season 0. That arrangement is deliberate - this tool's
/// own earlier work put it there - and without somewhere to record the decision it is reported
/// for ever and buries the 109 rows that are still open questions.
/// </para>
/// <para>
/// Filed by SERIES id and episode code, which is the difference from the other two: the
/// mismatch list keys on one folder per row, the mixed-quality list on a whole series, and here
/// a decision is about ONE episode. Voyager's 83 rows are 83 separate judgements - "this bonus
/// feature is deliberately S00E39" - and rolling them into one series-level decision would hide
/// an 84th arriving later.
/// </para>
/// <para>
/// The series NAME plus the code is kept as a fallback because the series id can move: a
/// corrected provider id does it, and so does a series that was deleted and re-read. It is used
/// only where it is unambiguous among the rows on offer, for the reason the mixed-quality list
/// writes down - this library holds three series called "Doctor Who".
/// </para>
/// </remarks>
public sealed class SurplusEpisodeOkList : IOkList
{
    private readonly Dictionary<string, Entry> _byKey = new(StringComparer.Ordinal);

    private SurplusEpisodeOkList(string path)
    {
        Path = path;
    }

    /// <inheritdoc />
    public string Path { get; }

    /// <inheritdoc />
    public int Count => _byKey.Count;

    /// <summary>
    /// Reads the list, or starts an empty one when there is no file yet.
    /// </summary>
    /// <returns>The list.</returns>
    /// <exception cref="InvalidOperationException">The file exists and cannot be read.</exception>
    /// <remarks>
    /// A broken file is a hard failure, for the reason the other two lists already write down:
    /// an empty list looks exactly like "nothing marked yet", and the next mark would write it
    /// over a hand-curated one.
    /// </remarks>
    public static SurplusEpisodeOkList Load()
    {
        var list = new SurplusEpisodeOkList(
            System.IO.Path.Combine(Paths.Root, "Jellyfin-Lint-SurplusEpisodeOk.json"));
        if (!File.Exists(list.Path))
        {
            return list;
        }

        List<Entry>? entries;
        try
        {
            entries = JsonSerializer.Deserialize<List<Entry>>(File.ReadAllText(list.Path), JsonOptions.Read);
        }
        catch (JsonException ex)
        {
            throw new InvalidOperationException(
                "the surplus-episode list at " + list.Path + " cannot be read: " + ex.Message
                + " - fix or remove the file; carrying on would overwrite it with an empty one",
                ex);
        }

        foreach (var entry in entries ?? [])
        {
            if (!string.IsNullOrEmpty(entry.Key))
            {
                list._byKey[entry.Key] = entry;
            }
        }

        Log.Info("the surplus-episode list holds " + list.Count + " entry(s)");
        return list;
    }

    /// <inheritdoc />
    public string? Save()
    {
        try
        {
            var ordered = _byKey.Values
                .OrderBy(e => e.Name, StringComparer.OrdinalIgnoreCase)
                .ThenBy(e => e.Code, StringComparer.Ordinal)
                .ToList();
            File.WriteAllText(
                Path, JsonSerializer.Serialize(ordered, JsonOptions.Write), new UTF8Encoding(false));
            return null;
        }
        catch (IOException ex)
        {
            return ex.Message;
        }
        catch (UnauthorizedAccessException ex)
        {
            return ex.Message;
        }
    }

    /// <inheritdoc />
    public OkSplit Split(IEnumerable<object> rows, string missingLabel)
    {
        var all = rows.OfType<Row>().Where(r => !r.IsPlaceholder).ToList();

        var unique = all
            .Where(r => !string.IsNullOrEmpty(r.FallbackKey))
            .GroupBy(r => r.FallbackKey, StringComparer.OrdinalIgnoreCase)
            .Where(g => g.Count() == 1)
            .ToDictionary(g => g.Key, g => g.Single(), StringComparer.OrdinalIgnoreCase);

        var pending = new List<object>();
        var ok = new List<object>();
        var matched = new HashSet<string>(StringComparer.Ordinal);
        var migrated = false;

        foreach (var row in all)
        {
            var entry = Find(row, unique, ref migrated);
            if (entry is null)
            {
                pending.Add(row);
                continue;
            }

            row.Reason = entry.Reason;
            row.Added = entry.Added;
            row.IsMissing = false;
            ok.Add(row);
            matched.Add(entry.Key);
        }

        // A decision the scan no longer returns stays listed and greyed rather than dropped.
        // Here that is the interesting direction: it means the catalogue has since GROWN to
        // cover the episode, so the question the decision answered is gone - and that is worth
        // seeing, because the entry can then be taken back out.
        foreach (var entry in _byKey.Values.Where(e => !matched.Contains(e.Key)))
        {
            ok.Add(new Row
            {
                TabKey = "Surplus",
                Series = entry.Name,
                Finding = entry.Finding + " (" + missingLabel + ")",
                DecisionKey = entry.Key,
                FallbackKey = string.IsNullOrEmpty(entry.Name) ? string.Empty : entry.Name + " " + entry.Code,
                Reason = entry.Reason,
                Added = entry.Added,
                IsMissing = true
            });
        }

        return new OkSplit(
            pending,
            ok.Cast<Row>()
                .OrderBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase)
                .ThenBy(r => r.SortKey, StringComparer.Ordinal)
                .Cast<object>()
                .ToList(),
            migrated);
    }

    /// <inheritdoc />
    /// <remarks>
    /// The date is invariant on purpose: it goes into a file, and <c>yyyy-MM-dd</c> formats in
    /// the machine's CALENDAR, so under ar-SA the same instant writes as 1448-02-16.
    /// </remarks>
    public int Mark(IEnumerable<object> rows, string reason)
    {
        var today = DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var marked = 0;
        foreach (var row in rows.OfType<Row>())
        {
            if (string.IsNullOrEmpty(row.DecisionKey))
            {
                continue;
            }

            _byKey[row.DecisionKey] = new Entry
            {
                Key = row.DecisionKey,
                Name = row.Series,
                Code = row.SortKey,
                Finding = row.Finding,
                Reason = reason,
                Added = today
            };
            marked++;
        }

        return marked;
    }

    /// <inheritdoc />
    public int Unmark(IEnumerable<object> rows)
        => rows.OfType<Row>().Count(r => !string.IsNullOrEmpty(r.DecisionKey) && _byKey.Remove(r.DecisionKey));

    private Entry? Find(Row row, Dictionary<string, Row> unique, ref bool migrated)
    {
        if (!string.IsNullOrEmpty(row.DecisionKey) && _byKey.TryGetValue(row.DecisionKey, out var byKey))
        {
            return byKey;
        }

        if (string.IsNullOrEmpty(row.FallbackKey) || string.IsNullOrEmpty(row.DecisionKey))
        {
            return null;
        }

        // The name and code have to point back at THIS row, or it is not a fallback but a
        // coincidence.
        if (!unique.TryGetValue(row.FallbackKey, out var owner) || !ReferenceEquals(owner, row))
        {
            return null;
        }

        var stored = _byKey.Values.FirstOrDefault(
            e => string.Equals(e.Name + " " + e.Code, row.FallbackKey, StringComparison.OrdinalIgnoreCase));
        if (stored is null)
        {
            return null;
        }

        _byKey.Remove(stored.Key);
        var moved = stored with { Key = row.DecisionKey };
        _byKey[row.DecisionKey] = moved;
        migrated = true;
        Log.Info("the surplus-episode decision for " + row.Series + " " + row.SortKey
            + " moved to " + row.DecisionKey);
        return moved;
    }

    /// <summary>One stored decision.</summary>
    /// <remarks>
    /// Settable properties rather than positional parameters: this is what the JSON on disk
    /// looks like, and a file written by an older version can be missing a field.
    /// </remarks>
    public sealed record Entry
    {
        /// <summary>Gets or sets the series id and episode code, which is the primary key.</summary>
        public string Key { get; set; } = string.Empty;

        /// <summary>Gets or sets the series name, half the fallback key and what is shown.</summary>
        public string Name { get; set; } = string.Empty;

        /// <summary>Gets or sets the episode code, the other half of the fallback key.</summary>
        public string Code { get; set; } = string.Empty;

        /// <summary>Gets or sets what the finding said when it was marked.</summary>
        public string Finding { get; set; } = string.Empty;

        /// <summary>Gets or sets why counting differently is fine here.</summary>
        public string Reason { get; set; } = string.Empty;

        /// <summary>Gets or sets the day it was marked, <c>yyyy-MM-dd</c>.</summary>
        public string Added { get; set; } = string.Empty;
    }
}
