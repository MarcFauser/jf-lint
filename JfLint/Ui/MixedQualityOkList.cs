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
/// The "no better release exists" list of the mixed-quality tab.
/// </summary>
/// <remarks>
/// <para>
/// A series at more than one quality level is a shopping list, not a fault - and some entries
/// on it will never be bought. <em>One Piece</em> holds 27 release folders across three levels
/// and the early episodes were never made in anything better; without somewhere to put that,
/// the tab reports it for ever and the entries that CAN be improved hide behind it.
/// </para>
/// <para>
/// Filed by the series' grouping key rather than by a path, which is the difference from
/// <see cref="MismatchOkList"/>: there each row is one folder, here one row is nine of them.
/// The key exists for every row the tab can produce - a series without one is never merged
/// across folders and therefore never mixed - so there is no case where the finding has no
/// key to file it under.
/// </para>
/// <para>
/// The name is kept as a fallback because the key CAN move: correcting a wrong provider id
/// does it, and so does adding a <c>customid</c>, which promotes the key from Tvdb to Custom.
/// The fallback is used only when the name is unambiguous among the rows offered - this
/// library holds three different series called "Doctor Who" and two called "One Piece", and
/// attaching one's decision to another would be worse than losing it.
/// </para>
/// </remarks>
public sealed class MixedQualityOkList : IOkList
{
    private readonly Dictionary<string, Entry> _byKey = new(StringComparer.Ordinal);

    private MixedQualityOkList(string path)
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
    /// A broken file is a hard failure, for the reason the mismatch list already writes down:
    /// an empty list looks exactly like "nothing marked yet", and the next mark would write it
    /// over a hand-curated one.
    /// </remarks>
    public static MixedQualityOkList Load()
    {
        var list = new MixedQualityOkList(
            System.IO.Path.Combine(Paths.Root, "Jellyfin-Lint-MixedQualityOk.json"));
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
                "the mixed-quality \"no better release\" list at " + list.Path + " cannot be read: "
                + ex.Message + " - fix or remove the file; carrying on would overwrite it with an empty one",
                ex);
        }

        foreach (var entry in entries ?? [])
        {
            if (!string.IsNullOrEmpty(entry.Key))
            {
                list._byKey[entry.Key] = entry;
            }
        }

        Log.Info("the mixed-quality \"no better release\" list holds " + list.Count + " entry(s)");
        return list;
    }

    /// <inheritdoc />
    public string? Save()
    {
        try
        {
            var ordered = _byKey.Values.OrderBy(e => e.Name, StringComparer.OrdinalIgnoreCase).ToList();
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

        // Only names that identify ONE row may act as a fallback. Built from the rows offered
        // rather than from the stored file, because it is the current findings a stale entry
        // would be re-attached to.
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

        // A stored decision the scan no longer returns stays listed and greyed rather than
        // dropped - the series may simply have become uniform, and that is worth seeing so the
        // entry can be taken back out.
        foreach (var entry in _byKey.Values.Where(e => !matched.Contains(e.Key)))
        {
            ok.Add(new Row
            {
                TabKey = "MixedQuality",
                Series = entry.Name,
                Finding = entry.Finding + " (" + missingLabel + ")",
                DecisionKey = entry.Key,
                FallbackKey = entry.Name,
                Reason = entry.Reason,
                Added = entry.Added,
                IsMissing = true
            });
        }

        return new OkSplit(
            pending,
            ok.Cast<Row>().OrderBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase).Cast<object>().ToList(),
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

        // The name has to point back at THIS row, or it is not a fallback but a coincidence.
        if (!unique.TryGetValue(row.FallbackKey, out var owner) || !ReferenceEquals(owner, row))
        {
            return null;
        }

        var stored = _byKey.Values.FirstOrDefault(
            e => string.Equals(e.Name, row.FallbackKey, StringComparison.OrdinalIgnoreCase));
        if (stored is null)
        {
            return null;
        }

        _byKey.Remove(stored.Key);
        var moved = stored with { Key = row.DecisionKey };
        _byKey[row.DecisionKey] = moved;
        migrated = true;
        Log.Info("the mixed-quality decision for " + row.Series + " moved to " + row.DecisionKey);
        return moved;
    }

    /// <summary>One stored decision.</summary>
    /// <remarks>
    /// Settable properties rather than positional parameters: this is what the JSON on disk
    /// looks like, and a file written by an older version can be missing a field.
    /// </remarks>
    public sealed record Entry
    {
        /// <summary>Gets or sets the series' grouping key, which is the primary key.</summary>
        public string Key { get; set; } = string.Empty;

        /// <summary>Gets or sets the series name, the fallback key and what is shown.</summary>
        public string Name { get; set; } = string.Empty;

        /// <summary>Gets or sets the levels it stood at when it was marked.</summary>
        public string Finding { get; set; } = string.Empty;

        /// <summary>Gets or sets why no better release is coming.</summary>
        public string Reason { get; set; } = string.Empty;

        /// <summary>Gets or sets the day it was marked, <c>yyyy-MM-dd</c>.</summary>
        public string Added { get; set; } = string.Empty;
    }
}
