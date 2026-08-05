#nullable enable

using System;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;

namespace JfLint.Ui;

/// <summary>
/// What was typed into the search box, turned into something a row can be held against.
/// </summary>
/// <remarks>
/// <para>
/// Two things at once, because they are the same mechanism. The text is split on whitespace
/// into TERMS and <b>every term has to be found</b> - so "star trek" finds the rows that
/// mention both, in whichever column each of them happens to sit. And a term containing
/// <c>*</c> or <c>?</c> is a pattern rather than a literal, so <c>ger*an</c> finds "German".
/// </para>
/// <para>
/// Parsed once per search, not per row: the terms and any compiled patterns are built here
/// and then asked about 9,683 rows. Doing it per row is how a search gets slow enough to
/// need a rewrite.
/// </para>
/// <para>
/// A term matches if it is found in ANY of the columns the tab shows - not all of them in
/// the same one. "star trek" should find a row whose series is Star Trek and a row that has
/// "star" in the title and "trek" in the folder; requiring one field to hold both would make
/// two words less useful than one.
/// </para>
/// </remarks>
public sealed class SearchQuery
{
    private readonly Term[] _terms;

    private SearchQuery(Term[] terms)
    {
        _terms = terms;
    }

    /// <summary>Gets a query that matches everything, for an empty box.</summary>
    public static SearchQuery Empty { get; } = new([]);

    /// <summary>Gets a value indicating whether this query filters anything out.</summary>
    public bool IsEmpty => _terms.Length == 0;

    /// <summary>
    /// Parses what the user typed.
    /// </summary>
    /// <param name="text">The raw box contents.</param>
    /// <returns>The query.</returns>
    public static SearchQuery Parse(string? text)
    {
        var parts = (text ?? string.Empty).Split(
            (char[]?)null, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        if (parts.Length == 0)
        {
            return Empty;
        }

        var terms = new List<Term>(parts.Length);
        foreach (var part in parts)
        {
            terms.Add(Term.For(part));
        }

        return new SearchQuery(terms.ToArray());
    }

    /// <summary>
    /// Whether a row satisfies every term.
    /// </summary>
    /// <param name="values">The row's searchable values, in any order.</param>
    /// <param name="count">How many of <paramref name="values"/> to look at.</param>
    /// <returns>True when each term was found somewhere.</returns>
    public bool Matches(string?[] values, int count)
    {
        for (var t = 0; t < _terms.Length; t++)
        {
            var found = false;
            for (var v = 0; v < count && !found; v++)
            {
                found = _terms[t].Matches(values[v]);
            }

            if (!found)
            {
                return false;
            }
        }

        return true;
    }

    /// <summary>One word out of the box: a substring, or a pattern if it holds a wildcard.</summary>
    private readonly struct Term
    {
        private readonly string? _literal;
        private readonly Regex? _pattern;

        private Term(string? literal, Regex? pattern)
        {
            _literal = literal;
            _pattern = pattern;
        }

        public static Term For(string word)
            => word.Contains('*', StringComparison.Ordinal) || word.Contains('?', StringComparison.Ordinal)
                ? new Term(null, Compile(word))
                : new Term(word, null);

        public bool Matches(string? value)
        {
            if (value is null)
            {
                return false;
            }

            return _pattern is null
                ? value.Contains(_literal!, StringComparison.OrdinalIgnoreCase)
                : _pattern.IsMatch(value);
        }

        /// <summary>
        /// Turns a wildcard word into a regular expression.
        /// </summary>
        /// <param name="word">The word, holding <c>*</c> or <c>?</c>.</param>
        /// <returns>The pattern.</returns>
        /// <remarks>
        /// <para>
        /// Escaped first and the wildcards put back afterwards, so everything else in the
        /// word - a dot, a bracket, a plus - stays the literal character the user typed. A
        /// folder name is full of dots; treating them as "any character" would quietly widen
        /// every search.
        /// </para>
        /// <para>
        /// Unanchored, because that is what the rest of the search does: <c>ger*an</c> finds
        /// "German" inside a longer name, exactly as <c>ger</c> would.
        /// </para>
        /// <para>
        /// NonBacktracking, so a pattern like <c>*a*a*a*</c> cannot take exponential time on
        /// a long folder name. It costs a little on simple patterns and removes a class of
        /// hang that would look like the tool freezing.
        /// </para>
        /// </remarks>
        private static Regex Compile(string word)
        {
            var pattern = new StringBuilder();
            foreach (var c in word)
            {
                pattern.Append(c switch
                {
                    '*' => ".*",
                    '?' => ".",
                    _ => Regex.Escape(c.ToString())
                });
            }

            return new Regex(
                pattern.ToString(),
                RegexOptions.IgnoreCase | RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);
        }
    }
}
