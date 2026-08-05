#nullable enable

using System;
using System.Collections.Generic;
using System.Reflection;

namespace JfLint.Ui;

/// <summary>
/// The searchable text of a row, with the reflection done once per grid rather than per cell.
/// </summary>
/// <remarks>
/// <para>
/// The filter used to call <c>type.GetProperty(name).GetValue(row)</c> for every column of
/// every row on every keystroke. On the missing-episode tab that is four name lookups across
/// 4,398 rows, and the global search asks thirteen tabs at once - 9,683 rows.
/// </para>
/// <para>
/// A <see cref="PropertyInfo"/> for a given type and name never changes, so it is resolved
/// once and kept. What is left per row is the <c>GetValue</c> and the comparison, which is
/// the work itself rather than the overhead around it.
/// </para>
/// <para>
/// The type is remembered with the accessors. One grid holds one row shape today, but
/// "today" is not a guarantee worth a wrong answer: a row of another type resolves its own
/// rather than silently matching nothing.
/// </para>
/// </remarks>
public sealed class RowText
{
    private readonly IReadOnlyList<string> _paths;

    // Reused between rows. The values of ONE row at a time, so a search over 9,683 rows does
    // not allocate 9,683 arrays for the collector to take away again.
    private readonly string?[] _values;

    private Type? _resolvedFor;
    private PropertyInfo?[] _accessors = [];

    /// <summary>
    /// Initializes a new instance of the <see cref="RowText"/> class.
    /// </summary>
    /// <param name="paths">
    /// The property names to search, which are the columns the tab SHOWS. Searching hidden
    /// fields finds rows for reasons the reader cannot see, which reads as a broken filter.
    /// </param>
    public RowText(IReadOnlyList<string> paths)
    {
        _paths = paths;
        _values = new string?[paths.Count];
    }

    /// <summary>Whether a row satisfies the query.</summary>
    /// <param name="row">The row.</param>
    /// <param name="query">What was typed.</param>
    /// <returns>True when every term was found somewhere in the searched columns.</returns>
    public bool Matches(object row, SearchQuery query)
    {
        if (query.IsEmpty)
        {
            return true;
        }

        var accessors = AccessorsFor(row.GetType());
        for (var i = 0; i < accessors.Length; i++)
        {
            _values[i] = accessors[i]?.GetValue(row)?.ToString();
        }

        return query.Matches(_values, accessors.Length);
    }

    private PropertyInfo?[] AccessorsFor(Type type)
    {
        if (_resolvedFor == type)
        {
            return _accessors;
        }

        var resolved = new PropertyInfo?[_paths.Count];
        for (var i = 0; i < _paths.Count; i++)
        {
            resolved[i] = type.GetProperty(_paths[i]);
        }

        _resolvedFor = type;
        _accessors = resolved;
        return resolved;
    }
}
