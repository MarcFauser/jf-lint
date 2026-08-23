#nullable enable

namespace JfLint.Ui;

/// <summary>
/// What to hand explorer.exe so it opens the right thing.
/// </summary>
/// <remarks>
/// Its own type so the decision can be asserted without launching a window manager. There
/// are only two branches and they are easy to get backwards - which is exactly how a folder
/// ended up opening its PARENT for months.
/// </remarks>
public static class ExplorerCommand
{
    /// <summary>
    /// Builds the command line after the executable.
    /// </summary>
    /// <param name="path">The Windows path to show.</param>
    /// <param name="isDirectory">Whether that path is a folder.</param>
    /// <returns>The argument string.</returns>
    /// <remarks>
    /// <para>
    /// <c>/select,</c> opens the containing folder and highlights the item in it. For a FILE
    /// that is the only thing that works - handed a file as a plain argument, Explorer tries
    /// to open it as a folder and fails.
    /// </para>
    /// <para>
    /// For a FOLDER it is the wrong end of the stick: the user double-clicked that folder and
    /// gets its parent with it highlighted, one level up from where they were going. Every
    /// row on the findings tabs points at a folder, so that was every double-click.
    /// </para>
    /// </remarks>
    public static string Argument(string path, bool isDirectory)
        => isDirectory ? "\"" + path + "\"" : "/select,\"" + path + "\"";
}
