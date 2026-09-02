#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using JfLint.Scans;

namespace JfLint.Ui;

/// <summary>
/// The "checked, this one is fine" list of the name-vs-folder tab.
/// </summary>
/// <remarks>
/// <para>
/// That tab compares the name Jellyfin recognised against the folder on disk, and a low
/// overlap is a signal, not a verdict: a correct German distributor title over an English
/// release folder scores near zero and is perfectly right. Without somewhere to put those,
/// the list can never be worked down - the same known-good rows come back on every scan and
/// the real hits hide among them.
/// </para>
/// <para>
/// So a marked row moves to the lower grid and the decision is written next to the tool,
/// keyed by the item's own folder path. The scan is untouched; the split happens on bind.
/// </para>
/// </remarks>
public sealed class MismatchOkList : IOkList
{
    /// <summary>Splits rows the window hands over as objects.</summary>
    /// <param name="rows">What the scan returned.</param>
    /// <param name="missingLabel">The word for a stored entry the scan no longer returns.</param>
    /// <returns>The two lists, and whether the file needs writing back.</returns>
    /// <remarks>
    /// The adapter, and it keeps the typed methods below untouched. <c>OfType</c> rather than
    /// <c>Cast</c> because this tab's grid is the only caller today but the interface does not
    /// promise that: a foreign row should be left alone, not crash the bind.
    /// </remarks>
    OkSplit IOkList.Split(IEnumerable<object> rows, string missingLabel)
    {
        var result = Split(rows.OfType<MismatchRow>(), missingLabel);
        return new OkSplit(
            result.Pending.Cast<object>().ToList(),
            result.Ok.Cast<object>().ToList(),
            result.Migrated);
    }

    /// <inheritdoc />
    int IOkList.Mark(IEnumerable<object> rows, string reason) => Mark(rows.OfType<MismatchRow>(), reason);

    /// <inheritdoc />
    int IOkList.Unmark(IEnumerable<object> rows) => Unmark(rows.OfType<MismatchRow>());

    private readonly Dictionary<string, Entry> _byPath = new(StringComparer.OrdinalIgnoreCase);

    private MismatchOkList(string path)
    {
        Path = path;
    }

    /// <summary>Gets where the list is kept.</summary>
    public string Path { get; }

    /// <summary>Gets how many decisions are stored.</summary>
    public int Count => _byPath.Count;

    /// <summary>
    /// Reads the list, or starts an empty one when there is no file yet.
    /// </summary>
    /// <returns>The list.</returns>
    /// <exception cref="InvalidOperationException">The file exists and cannot be read.</exception>
    /// <remarks>
    /// A broken file is a hard failure and deliberately so. Falling back to an empty list
    /// would look like "nothing has been marked yet", and the very next "mark as OK" would
    /// write that empty list straight over a hand-curated one. The same reasoning the
    /// PowerShell version wrote down, and the reason it does not catch and shrug either.
    /// </remarks>
    public static MismatchOkList Load()
    {
        var list = new MismatchOkList(System.IO.Path.Combine(Paths.Root, "Jellyfin-Lint-MismatchOk.json"));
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
                "the \"checked & OK\" list at " + list.Path + " cannot be read: " + ex.Message
                + " - fix or remove the file; carrying on would overwrite it with an empty one", ex);
        }

        foreach (var entry in entries ?? [])
        {
            if (!string.IsNullOrEmpty(entry.FolderPath))
            {
                list._byPath[entry.FolderPath] = entry;
            }
        }

        Log.Info("the \"checked & OK\" list holds " + list.Count + " entry(s)");
        return list;
    }

    /// <summary>
    /// Writes the list back.
    /// </summary>
    /// <returns>Null when it worked, otherwise what went wrong.</returns>
    /// <remarks>
    /// UTF-8 without a BOM and sorted by folder, so the file stays readable and a diff shows
    /// what changed rather than the whole thing.
    /// </remarks>
    public string? Save()
    {
        try
        {
            var ordered = _byPath.Values.OrderBy(e => e.Folder, StringComparer.OrdinalIgnoreCase).ToList();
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

    /// <summary>
    /// Splits a scan's rows into those still to check and those already judged fine.
    /// </summary>
    /// <param name="rows">What the scan returned.</param>
    /// <param name="missingLabel">The word for a stored entry the scan no longer returns.</param>
    /// <returns>The two lists, and whether the stored file needs writing back.</returns>
    /// <remarks>
    /// <para>
    /// Matched by folder path first, and by the bare folder NAME as a fallback: a release
    /// folder moved to another disk keeps its decision, and its stored path is rewritten to
    /// the new one - which is the case that needs saving afterwards.
    /// </para>
    /// <para>
    /// Stored entries the scan no longer returns are still listed, greyed out and marked
    /// missing, rather than dropped. Dropping them would hide decisions that no longer apply;
    /// listing them lets the file be worked down too.
    /// </para>
    /// </remarks>
    public Result Split(IEnumerable<MismatchRow> rows, string missingLabel)
    {
        var byLeaf = new Dictionary<string, Entry>(StringComparer.OrdinalIgnoreCase);
        foreach (var entry in _byPath.Values)
        {
            if (!string.IsNullOrEmpty(entry.Folder))
            {
                byLeaf[entry.Folder] = entry;
            }
        }

        var pending = new List<MismatchRow>();
        var ok = new List<MismatchRow>();
        var matched = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var migrated = false;

        foreach (var row in rows)
        {
            var entry = Find(row, byLeaf, ref migrated);
            if (entry is null)
            {
                pending.Add(row);
                continue;
            }

            ok.Add(row with { Reason = entry.Reason, Added = entry.Added, IsMissing = false });
            if (!string.IsNullOrEmpty(entry.FolderPath))
            {
                matched.Add(entry.FolderPath);
            }
        }

        foreach (var entry in _byPath.Values)
        {
            if (!string.IsNullOrEmpty(entry.FolderPath) && matched.Contains(entry.FolderPath))
            {
                continue;
            }

            ok.Add(new MismatchRow(
                entry.Name, entry.Name, entry.Folder,
                entry.Kind + " (" + missingLabel + ")", entry.Type,
                string.Empty, 0, string.Empty, entry.FolderPath, entry.Folder, string.Empty)
            {
                Reason = entry.Reason,
                Added = entry.Added,
                IsMissing = true
            });
        }

        return new Result(
            pending,
            ok.OrderBy(r => r.Folder, StringComparer.OrdinalIgnoreCase).ToList(),
            migrated);
    }

    /// <summary>
    /// Records a decision for each row.
    /// </summary>
    /// <param name="rows">The rows being marked.</param>
    /// <param name="reason">Why they are fine. May be empty.</param>
    /// <returns>How many were recorded.</returns>
    /// <remarks>
    /// The date is invariant on purpose. It goes into a file, and
    /// <c>ToString("yyyy-MM-dd")</c> formats in the machine's CALENDAR - under ar-SA the same
    /// instant writes as 1448-02-16, which sorts and compares as nonsense anywhere else.
    /// </remarks>
    public int Mark(IEnumerable<MismatchRow> rows, string reason)
    {
        var today = DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var marked = 0;
        foreach (var row in rows)
        {
            if (string.IsNullOrEmpty(row.FolderPath))
            {
                continue;
            }

            _byPath[row.FolderPath] = new Entry
            {
                FolderPath = row.FolderPath,
                Name = row.JellyfinName,
                Folder = row.Folder,
                Kind = row.Kind,
                Type = row.Type,
                Reason = reason,
                Added = today
            };
            marked++;
        }

        return marked;
    }

    /// <summary>Takes the decision back for each row.</summary>
    /// <param name="rows">The rows being unmarked.</param>
    /// <returns>How many were removed.</returns>
    public int Unmark(IEnumerable<MismatchRow> rows)
        => rows.Count(row => !string.IsNullOrEmpty(row.FolderPath) && _byPath.Remove(row.FolderPath));

    private Entry? Find(MismatchRow row, Dictionary<string, Entry> byLeaf, ref bool migrated)
    {
        if (!string.IsNullOrEmpty(row.FolderPath) && _byPath.TryGetValue(row.FolderPath, out var byPath))
        {
            return byPath;
        }

        if (string.IsNullOrEmpty(row.Folder)
            || !byLeaf.TryGetValue(row.Folder, out var byName)
            || string.IsNullOrEmpty(row.FolderPath))
        {
            return null;
        }

        // Same release folder under a new path - moved between disks, or a renamed parent.
        // Keep the decision and re-key it, or the row would come back as unchecked and the
        // stale entry would sit in the file as "missing" beside it.
        if (!string.IsNullOrEmpty(byName.FolderPath))
        {
            _byPath.Remove(byName.FolderPath);
        }

        var moved = byName with { FolderPath = row.FolderPath };
        _byPath[row.FolderPath] = moved;
        migrated = true;
        Log.Info("the \"checked & OK\" entry for " + row.Folder + " moved to " + row.FolderPath);
        return moved;
    }

    /// <summary>What a split produced.</summary>
    /// <param name="Pending">Rows still to look at.</param>
    /// <param name="Ok">Rows already judged fine, plus stored entries the scan did not return.</param>
    /// <param name="Migrated">Whether a decision was re-keyed and the file needs writing.</param>
    public sealed record Result(
        IReadOnlyList<MismatchRow> Pending, IReadOnlyList<MismatchRow> Ok, bool Migrated);

    /// <summary>One stored decision.</summary>
    /// <remarks>
    /// A record with settable properties rather than positional parameters: this is what the
    /// JSON on disk looks like, and a file written by an older version can be missing a field.
    /// </remarks>
    public sealed record Entry
    {
        /// <summary>Gets or sets the item's own folder, which is the key.</summary>
        public string FolderPath { get; set; } = string.Empty;

        /// <summary>Gets or sets the name Jellyfin recognised at the time.</summary>
        public string Name { get; set; } = string.Empty;

        /// <summary>Gets or sets the bare folder name, the fallback key.</summary>
        public string Folder { get; set; } = string.Empty;

        /// <summary>Gets or sets "Series" or "Movie", translated.</summary>
        public string Kind { get; set; } = string.Empty;

        /// <summary>Gets or sets the same, untranslated.</summary>
        public string Type { get; set; } = string.Empty;

        /// <summary>Gets or sets why it is fine.</summary>
        public string Reason { get; set; } = string.Empty;

        /// <summary>Gets or sets the day it was marked, <c>yyyy-MM-dd</c>.</summary>
        public string Added { get; set; } = string.Empty;
    }
}
