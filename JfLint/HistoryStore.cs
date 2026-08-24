#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using Microsoft.Data.Sqlite;

namespace JfLint;

/// <summary>
/// The counts of every run, kept so they can be drawn over time.
/// </summary>
/// <remarks>
/// <para>
/// SQLite rather than a file of lines, for the reason the numbers are kept at all: the point
/// is a graph, and a graph wants "this tab, this group, this server, ordered by time" without
/// the reader having to parse anything. Any tool can open it - DB Browser, Python, Grafana -
/// and the tool itself never has to grow a viewer.
/// </para>
/// <para>
/// Several servers in one file, which is why <c>server_url</c> is on the run and not assumed.
/// The server's own id is stored beside it and is the better key: a URL changes when a port
/// or a hostname does, the id does not. A graph should group by <c>server_id</c> where it
/// exists and fall back to the URL.
/// </para>
/// <para>
/// Writing is best-effort. A history that cannot be written must never stop the tool from
/// showing its findings - the numbers are a by-product, not the product.
/// </para>
/// </remarks>
public sealed class HistoryStore
{
    private readonly string _path;

    /// <summary>Initialises a new instance of the <see cref="HistoryStore"/> class.</summary>
    /// <param name="path">The database file. Created if it is not there.</param>
    public HistoryStore(string path) => _path = path;

    /// <summary>The database file's name, next to the tool.</summary>
    public const string FileName = "jf-lint-history.db";

    /// <summary>
    /// Writes one run.
    /// </summary>
    /// <param name="serverUrl">Which server the numbers are about.</param>
    /// <param name="serverId">Its own id, if known - the stabler key.</param>
    /// <param name="serverName">Its name, for reading.</param>
    /// <param name="startedUtc">When the run started.</param>
    /// <param name="counts">What <see cref="RunSummary"/> made of it.</param>
    /// <returns>The new run's id.</returns>
    public long Record(
        string serverUrl,
        string? serverId,
        string? serverName,
        DateTime startedUtc,
        IReadOnlyList<TabCount> counts)
    {
        using var db = new SqliteConnection("Data Source=" + _path);
        db.Open();

        // One transaction for the schema and the whole run: a half-written run would show up
        // in a graph as a tab that suddenly has no findings, which is the one lie this file
        // must not tell.
        using var tx = db.BeginTransaction();
        Schema(db, tx);

        long runId;
        using (var cmd = db.CreateCommand())
        {
            cmd.Transaction = tx;
            cmd.CommandText =
                "INSERT INTO runs (server_url, server_id, server_name, started_utc) " +
                "VALUES ($url, $id, $name, $started); SELECT last_insert_rowid();";
            cmd.Parameters.AddWithValue("$url", serverUrl);
            cmd.Parameters.AddWithValue("$id", (object?)serverId ?? DBNull.Value);
            cmd.Parameters.AddWithValue("$name", (object?)serverName ?? DBNull.Value);

            // ISO 8601 in UTC with the separators escaped: a bare ':' in a .NET format string
            // is the CULTURE's time separator, which is a full stop in 21 installed cultures.
            cmd.Parameters.AddWithValue(
                "$started",
                startedUtc.ToString("yyyy-MM-dd'T'HH':'mm':'ss'Z'", CultureInfo.InvariantCulture));
            runId = (long)(cmd.ExecuteScalar() ?? 0L);
        }

        foreach (var count in counts)
        {
            using var cmd = db.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText =
                "INSERT INTO findings (run_id, tab, rank, label, count) " +
                "VALUES ($run, $tab, $rank, $label, $count)";
            cmd.Parameters.AddWithValue("$run", runId);
            cmd.Parameters.AddWithValue("$tab", count.Tab);
            cmd.Parameters.AddWithValue("$rank", (object?)count.Rank ?? DBNull.Value);
            cmd.Parameters.AddWithValue("$label", (object?)count.Label ?? DBNull.Value);
            cmd.Parameters.AddWithValue("$count", count.Count);
            cmd.ExecuteNonQuery();
        }

        tx.Commit();
        return runId;
    }

    private static void Schema(SqliteConnection db, SqliteTransaction tx)
    {
        using var cmd = db.CreateCommand();
        cmd.Transaction = tx;
        cmd.CommandText = """
            CREATE TABLE IF NOT EXISTS runs (
                id          INTEGER PRIMARY KEY AUTOINCREMENT,
                server_url  TEXT NOT NULL,
                server_id   TEXT,
                server_name TEXT,
                started_utc TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS findings (
                run_id INTEGER NOT NULL REFERENCES runs(id),
                tab    TEXT    NOT NULL,
                rank   INTEGER,
                label  TEXT,
                count  INTEGER NOT NULL
            );

            -- A graph reads "one tab of one server over time", so that is what is indexed.
            -- rank is in the key because the tab total (rank IS NULL) and its groups are
            -- separate series and are almost never wanted together.
            CREATE INDEX IF NOT EXISTS ix_findings_series ON findings (tab, rank, run_id);
            CREATE INDEX IF NOT EXISTS ix_runs_server ON runs (server_id, server_url, started_utc);
            """;
        cmd.ExecuteNonQuery();
    }
}
