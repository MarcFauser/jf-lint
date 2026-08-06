#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text.Json;

namespace JfLint;

/// <summary>
/// The window's texts, in one language with English underneath.
/// </summary>
/// <remarks>
/// <para>
/// English is loaded first and the chosen language is laid over it, so the fallback is
/// per key rather than per file: a language file that is missing three strings shows those
/// three in English instead of showing three blanks. That is the behaviour the PowerShell
/// version has, and <c>..\tmp\check-lang.ps1</c> already checks the files for it.
/// </para>
/// <para>
/// A key that exists in neither file comes back as <c>{{Key}}</c> rather than as an empty
/// string. An empty string is what a typo in a key name looks like, and it looks exactly
/// like a text that is meant to be empty - which is how one ships a blank column.
/// </para>
/// </remarks>
public sealed class Lang
{
    private readonly Dictionary<string, string> _texts = new(StringComparer.Ordinal);

    private Lang(string code)
    {
        Code = code;
    }

    /// <summary>Gets the language actually loaded, which is not always the one asked for.</summary>
    public string Code { get; }

    /// <summary>
    /// Gets the same texts in English, for anything written to the console.
    /// </summary>
    /// <remarks>
    /// The window is translated and the console is not - a line in a log or a pasted terminal
    /// window is read by whoever is helping, not only by whoever ran it. The PowerShell tool
    /// kept a second table for exactly this and passed it around as <c>$LangEn</c>.
    /// </remarks>
    public Lang InEnglish => string.Equals(Code, "en", StringComparison.OrdinalIgnoreCase)
        ? this
        : _english ??= Load("en");

    private Lang? _english;

    /// <summary>
    /// Loads English plus the requested language.
    /// </summary>
    /// <param name="wanted">
    /// A two-letter code, or null to take the system's UI language.
    /// </param>
    /// <returns>The table.</returns>
    public static Lang Load(string? wanted)
    {
        var code = string.IsNullOrWhiteSpace(wanted)
            ? CultureInfo.CurrentUICulture.TwoLetterISOLanguageName
            : wanted.Trim();

        var lang = new Lang(File.Exists(FileFor(code)) ? code : "en");
        Overlay(lang._texts, "en");
        if (!string.Equals(lang.Code, "en", StringComparison.OrdinalIgnoreCase))
        {
            Overlay(lang._texts, lang.Code);
        }

        return lang;
    }

    /// <summary>Gets one text.</summary>
    /// <param name="key">Its key.</param>
    /// <returns>The text, or the key in braces if there is none.</returns>
    public string T(string key)
        => _texts.TryGetValue(key, out var value) ? value : "{{" + key + "}}";

    /// <summary>Gets one text with its placeholders filled in.</summary>
    /// <param name="key">Its key.</param>
    /// <param name="args">What goes into {0}, {1}, ...</param>
    /// <returns>The formatted text.</returns>
    /// <remarks>
    /// Invariant on purpose. These strings travel: they end up in the window, on the console
    /// and in pasted screenshots, and a count that reads 1.234 in one place and 1,234 in
    /// another is a count nobody can compare.
    /// </remarks>
    public string T(string key, params object[] args)
        => string.Format(CultureInfo.InvariantCulture, T(key), args);

    private static string FileFor(string code) => Path.Combine(Paths.LangDir, code + ".json");

    private static void Overlay(Dictionary<string, string> into, string code)
    {
        var file = FileFor(code);
        if (!File.Exists(file))
        {
            return;
        }

        using var doc = JsonDocument.Parse(File.ReadAllText(file));
        foreach (var property in doc.RootElement.EnumerateObject())
        {
            if (property.Value.ValueKind == JsonValueKind.String)
            {
                into[property.Name] = property.Value.GetString() ?? string.Empty;
            }
        }
    }
}
