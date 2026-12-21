#nullable enable

using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Windows;

namespace JfLint.Ui;

/// <summary>
/// Says why there is no window.
/// </summary>
/// <remarks>
/// <para>
/// jf-lint.exe is a window program, so Windows attaches it to no console and its log goes
/// nowhere. Until 7.4.0 that made every failed start silent: measured 2026-12-21 with a release
/// zip, a double-click without a config - the first thing anybody who just unzipped it does -
/// ended after 0.2 s with exit code 1 and nothing on the screen. A typo in the config looked the
/// same, and so did a window that closed on an unhandled exception.
/// </para>
/// <para>
/// A system message box, where <see cref="Ask"/> deliberately is not one: that one belongs to a
/// window and takes its zoom and its styles, and here there is no window. It also depends on
/// nothing that may be the reason for the failure. Ctrl+C copies its text.
/// </para>
/// </remarks>
public static class FailureDialog
{
    /// <summary>
    /// How many lines of a message are shown. A config with one brace missing can yield dozens
    /// of compiler errors, and a message box taller than the screen hides its own button.
    /// </summary>
    private const int MaxLines = 12;

    /// <summary>Shows what stopped the tool, and returns when it has been read.</summary>
    /// <param name="ex">What was thrown.</param>
    /// <param name="language">The window's language, or null for the system's.</param>
    public static void Show(Exception ex, string? language)
        => MessageBox.Show(
            Describe(ex, language, CrashLog.Crashed, CrashLog.Written),
            AppInfo.Title,
            MessageBoxButton.OK,
            IsMissingConfig(ex) ? MessageBoxImage.Information : MessageBoxImage.Error);

    /// <summary>Shows a reason not to start that is not an exception.</summary>
    /// <param name="reason">The reason, as the log has it.</param>
    /// <param name="language">The window's language, or null for the system's.</param>
    public static void Show(string reason, string? language)
        => MessageBox.Show(
            CouldNotStart(TryLoad(language), reason), AppInfo.Title, MessageBoxButton.OK, MessageBoxImage.Error);

    /// <summary>Puts the message together.</summary>
    /// <param name="ex">What was thrown.</param>
    /// <param name="language">The window's language, or null for the system's.</param>
    /// <param name="crashed">Whether the window was already running.</param>
    /// <param name="logWritten">Whether the crash log holds a report about it.</param>
    /// <returns>The text to show.</returns>
    public static string Describe(Exception ex, string? language, bool crashed, bool logWritten)
    {
        var lang = TryLoad(language);
        if (crashed)
        {
            var what = ex.GetType().Name + ": " + Shorten(ex.Message);
            if (lang is null)
            {
                return what;
            }

            return lang.T("FailureCrashed", what)
                + (logWritten ? Environment.NewLine + Environment.NewLine
                    + lang.T("FailureCrashLog", Path.Combine(Paths.Root, CrashLog.FileName)) : string.Empty);
        }

        // Its own text, because this one is not a fault: everybody meets it once, and what they
        // need is the next step rather than an error.
        return lang is not null && IsMissingConfig(ex)
            ? lang.T("FailureNoConfig", ConfigLoader.TemplateName, ConfigLoader.FileName, Paths.Root)
            : CouldNotStart(lang, ex.Message);
    }

    private static string CouldNotStart(Lang? lang, string reason)
        => lang is null ? Shorten(reason) : lang.T("FailureStart", Shorten(reason));

    private static bool IsMissingConfig(Exception ex)
        => ex is FileNotFoundException { FileName: { } file }
            && string.Equals(Path.GetFileName(file), ConfigLoader.FileName, StringComparison.OrdinalIgnoreCase);

    private static string Shorten(string text)
    {
        var lines = text.ReplaceLineEndings("\n").Split('\n');
        return lines.Length <= MaxLines
            ? text
            : string.Join(Environment.NewLine, lines.Take(MaxLines))
                + Environment.NewLine
                + string.Create(CultureInfo.InvariantCulture, $"… (+{lines.Length - MaxLines})");
    }

    /// <summary>
    /// The texts, or null when they are what is broken - then the bare reason has to do.
    /// </summary>
    private static Lang? TryLoad(string? language)
    {
        try
        {
            return Lang.Load(language);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException)
        {
            return null;
        }
    }
}
