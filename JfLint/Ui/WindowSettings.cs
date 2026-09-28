#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace JfLint.Ui;

/// <summary>
/// The size, place, zoom and column widths, remembered between runs.
/// </summary>
/// <remarks>
/// <para>
/// The SAME file the PowerShell tool uses, and the same keys - the grid names match because
/// both call them <c>Grid_&lt;tab&gt;</c>. So a zoom set in one is the zoom in the other, and
/// when the PowerShell tool goes away nothing is left orphaned.
/// </para>
/// <para>
/// Which is why it is patched rather than rewritten. The PowerShell version stores things
/// this build knows nothing about - the removal dialog's size, the mismatch tab's splitter -
/// and serialising a C# type over the top would delete them. Reading the file as a tree and
/// changing only the keys this owns cannot.
/// </para>
/// </remarks>
public sealed class WindowSettings
{
    private const string FileName = "Jellyfin-Lint-WpfState.json";

    private WindowSettings(JsonObject root)
    {
        Root = root;
    }

    private JsonObject Root { get; }

    /// <summary>Reads the file, or starts an empty one.</summary>
    /// <returns>The state.</returns>
    public static WindowSettings Load()
    {
        try
        {
            var path = Path.Combine(Paths.Root, FileName);
            if (File.Exists(path)
                && JsonNode.Parse(File.ReadAllText(path)) is JsonObject parsed)
            {
                return new WindowSettings(parsed);
            }
        }
        catch (JsonException ex)
        {
            // A state file is a convenience. Losing the window size is not worth refusing to
            // start over, so a broken one is reported and replaced.
            Log.Warn("could not read " + FileName + " (" + ex.Message + ") - starting with defaults");
        }
        catch (IOException ex)
        {
            Log.Warn("could not read " + FileName + ": " + ex.Message);
        }
        catch (UnauthorizedAccessException ex)
        {
            // Both, the way Save() below does. File.ReadAllText documents this one as well,
            // and a catch written from the exception one happened to SEE rather than from the
            // API's contract is how a lock gets through: the neighbouring session had exactly
            // that, where File.Move reports a held file as UnauthorizedAccessException and not
            // as an IOException - the two are not related by inheritance.
            Log.Warn("could not read " + FileName + ": " + ex.Message);
        }

        return new WindowSettings([]);
    }

    /// <summary>Writes the file back, keeping whatever else was in it.</summary>
    public void Save()
    {
        try
        {
            File.WriteAllText(
                Path.Combine(Paths.Root, FileName),
                Root.ToJsonString(new JsonSerializerOptions { WriteIndented = true }),
                new UTF8Encoding(false));
        }
        catch (IOException ex)
        {
            Log.Warn("could not write " + FileName + ": " + ex.Message);
        }
        catch (UnauthorizedAccessException ex)
        {
            Log.Warn("could not write " + FileName + ": " + ex.Message);
        }
    }

    /// <summary>Reads a number, or null when it is absent or not one.</summary>
    /// <param name="key">Its key.</param>
    /// <returns>The value.</returns>
    public double? Number(string key)
        => Root[key] is JsonValue v && v.TryGetValue<double>(out var d) ? d : null;

    /// <summary>Reads a flag.</summary>
    /// <param name="key">Its key.</param>
    /// <returns>The value, or false.</returns>
    public bool Flag(string key)
        => Root[key] is JsonValue v && v.TryGetValue<bool>(out var b) && b;

    /// <summary>Reads a text, or null when it is absent or not one.</summary>
    /// <param name="key">Its key.</param>
    /// <returns>The value, which may be empty.</returns>
    public string? Text(string key)
        => Root[key] is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;

    /// <summary>Sets a text.</summary>
    /// <param name="key">Its key.</param>
    /// <param name="value">The value.</param>
    public void Set(string key, string value) => Root[key] = value;

    /// <summary>Sets a number.</summary>
    /// <param name="key">Its key.</param>
    /// <param name="value">The value.</param>
    public void Set(string key, double value) => Root[key] = value;

    /// <summary>Sets a flag.</summary>
    /// <param name="key">Its key.</param>
    /// <param name="value">The value.</param>
    public void Set(string key, bool value) => Root[key] = value;

    /// <summary>
    /// The saved widths of one grid's columns, by binding path.
    /// </summary>
    /// <param name="gridName">The grid, as <c>Grid_&lt;tab&gt;</c>.</param>
    /// <returns>The widths, empty when there are none.</returns>
    /// <remarks>
    /// Stored as strings, because that is how the PowerShell version writes them and the two
    /// have to read each other's file.
    /// </remarks>
    public Dictionary<string, double> Columns(string gridName)
    {
        var widths = new Dictionary<string, double>(StringComparer.Ordinal);
        if (Root["Columns"] is not JsonObject all || all[gridName] is not JsonObject grid)
        {
            return widths;
        }

        foreach (var pair in grid)
        {
            if (pair.Value is JsonValue value
                && double.TryParse(value.ToString(), NumberStyles.Float, CultureInfo.InvariantCulture, out var w)
                && w > 0)
            {
                widths[pair.Key] = w;
            }
        }

        return widths;
    }

    /// <summary>Remembers one grid's column widths.</summary>
    /// <param name="gridName">The grid.</param>
    /// <param name="widths">Width by binding path.</param>
    public void SetColumns(string gridName, IReadOnlyDictionary<string, double> widths)
    {
        if (Root["Columns"] is not JsonObject all)
        {
            all = [];
            Root["Columns"] = all;
        }

        var grid = new JsonObject();
        foreach (var pair in widths)
        {
            grid[pair.Key] = Math.Round(pair.Value).ToString(CultureInfo.InvariantCulture);
        }

        all[gridName] = grid;
    }
}
