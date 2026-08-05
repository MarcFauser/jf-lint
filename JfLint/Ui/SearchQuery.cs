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
/// In regex mode the splitting stops: the whole box is ONE pattern, because a space is a
/// perfectly ordinary character in a regular expression and <c>Star ?Trek</c> would otherwise
/// be two halves that each mean something else.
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
    /// <param name="regex">Whether the whole text is one regular expression.</param>
    /// <param name="query">The query, or <see cref="Empty"/> when the pattern is broken.</param>
    /// <param name="error">Why the pattern was rejected, or null.</param>
    /// <returns>True when the text could be understood.</returns>
    /// <remarks>
    /// It can fail, and only in regex mode: a half-typed <c>(Star|Trek</c> is not a pattern
    /// yet. That has to be reported rather than treated as "matches nothing", because with
    /// the debounce every header would read <c>(0/9683)</c> a fifth of a second after the
    /// opening bracket - which looks like an answer instead of an unfinished question.
    /// </remarks>
    public static bool TryParse(string? text, bool regex, out SearchQuery query, out string? error)
    {
        error = null;
        var raw = (text ?? string.Empty).Trim();
        if (raw.Length == 0)
        {
            query = Empty;
            return true;
        }

        if (regex)
        {
            try
            {
                query = new SearchQuery([Term.ForPattern(raw)]);
                return true;
            }
            catch (RegexParseException e)
            {
                query = Empty;
                error = e.Message;
                return false;
            }
        }

        var parts = raw.Split(
            (char[]?)null, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        var terms = new List<Term>(parts.Length);
        foreach (var part in parts)
        {
            terms.Add(Term.For(part));
        }

        query = new SearchQuery(terms.ToArray());
        return true;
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
        private const RegexOptions Common = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;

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

        /// <summary>The whole box as one regular expression, exactly as it was typed.</summary>
        /// <param name="pattern">What the user wrote.</param>
        /// <returns>The term.</returns>
        /// <exception cref="RegexParseException">The pattern is not valid.</exception>
        public static Term ForPattern(string pattern) => new(null, Build(pattern));

        public bool Matches(string? value)
        {
            if (value is null)
            {
                return false;
            }

            if (_pattern is null)
            {
                return value.Contains(_literal!, StringComparison.OrdinalIgnoreCase);
            }

            try
            {
                return _pattern.IsMatch(value);
            }
            catch (RegexMatchTimeoutException)
            {
                // Only reachable on the backtracking fallback below, and only for a pattern
                // that is pathological against this particular value. Counting it as "no
                // match" keeps the other 9,682 rows answerable; letting it out would take
                // down the whole filter over one cell.
                return false;
            }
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

            return Build(pattern.ToString());
        }

        /// <summary>
        /// Compiles a pattern so that no input can make it hang.
        /// </summary>
        /// <param name="pattern">The regular expression.</param>
        /// <returns>The compiled pattern.</returns>
        /// <remarks>
        /// <para>
        /// NonBacktracking first: it cannot take exponential time on <c>(a+)+b</c> or on
        /// <c>*a*a*a*</c> against a long folder name, and a hang here would look like the
        /// tool freezing rather than like a bad pattern.
        /// </para>
        /// <para>
        /// But it cannot do everything, and it says so at CONSTRUCTION rather than while
        /// matching - measured: <c>(?&lt;=Star)Trek</c> and <c>(\w+)\s+\1</c> both throw
        /// <see cref="NotSupportedException"/> the moment the Regex is built. Those are
        /// ordinary things to type once a box accepts real patterns, so the second attempt
        /// is the ordinary engine with a time limit: the guarantee weakens from "cannot" to
        /// "gives up after a quarter of a second", which is still not a freeze.
        /// </para>
        /// </remarks>
        private static Regex Build(string pattern)
        {
            try
            {
                return new Regex(pattern, Common | RegexOptions.NonBacktracking);
            }
            catch (NotSupportedException)
            {
                return new Regex(pattern, Common, TimeSpan.FromMilliseconds(250));
            }
        }
    }
}
