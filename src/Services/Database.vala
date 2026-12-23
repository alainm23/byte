/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.Database : Object {
    private const string SONG_COLUMNS = """
        id, catalog_id, title, artist, album, duration_ms, track_number,
        disc_number, artwork_url, date_added, position, release_date
    """;

    private const string ALBUM_GROUP = """
        SELECT album, artist, COUNT (*), artwork_url, MAX (date_added), MAX (release_date), SUM (duration_ms)
        FROM Songs
        WHERE album IS NOT NULL AND album != '' AND artist IS NOT NULL AND artist != ''
    """;

    private Sqlite.Database db;
    private string db_path;
    private string errormsg;
    private string sql;

    public bool is_opened { get; private set; default = false; }

    public signal void songs_changed ();

    private static Database? _instance;
    public static Database get_default () {
        if (_instance == null) {
            _instance = new Database ();
        }

        return _instance;
    }

    public void init_database () {
        string data_dir = Path.build_filename (Environment.get_user_data_dir (), Byte.Config.APPLICATION_ID);
        DirUtils.create_with_parents (data_dir, 0700);

        db_path = Path.build_filename (data_dir, "library.db");
        if (Sqlite.Database.open (db_path, out db) != Sqlite.OK) {
            warning ("Could not open the database %s: %s", db_path, db.errmsg ());
            return;
        }

        create_tables ();
        patch_database ();
        create_indexes ();
        is_opened = true;
    }

    private void create_tables () {
        sql = """
            CREATE TABLE IF NOT EXISTS Songs (
                id              TEXT PRIMARY KEY,
                catalog_id      TEXT,
                title           TEXT NOT NULL,
                artist          TEXT,
                album           TEXT,
                duration_ms     INTEGER,
                track_number    INTEGER,
                disc_number     INTEGER,
                artwork_url     TEXT,
                date_added      TEXT,
                position        INTEGER,
                release_date    TEXT
            );
        """;

        if (db.exec (sql, null, out errormsg) != Sqlite.OK) {
            warning (errormsg);
        }
    }

    // Columns added after the first release; the next sync fills them in.
    private void patch_database () {
        add_column ("Songs", "release_date", "TEXT");
    }

    private void add_column (string table, string column, string type) {
        if (column_exists (table, column)) {
            return;
        }

        sql = "ALTER TABLE %s ADD COLUMN %s %s;".printf (table, column, type);
        if (db.exec (sql, null, out errormsg) != Sqlite.OK) {
            warning (errormsg);
        }
    }

    private bool column_exists (string table, string column) {
        Sqlite.Statement stmt;

        sql = "PRAGMA table_info (%s);".printf (table);
        db.prepare_v2 (sql, sql.length, out stmt);

        while (stmt.step () == Sqlite.ROW) {
            if (stmt.column_text (1) == column) {
                return true;
            }
        }

        return false;
    }

    private void create_indexes () {
        sql = """
            CREATE INDEX IF NOT EXISTS idx_songs_date_added ON Songs (date_added DESC);
            CREATE INDEX IF NOT EXISTS idx_songs_artist_album ON Songs (artist, album);
        """;

        if (db.exec (sql, null, out errormsg) != Sqlite.OK) {
            warning (errormsg);
        }
    }

    /*
     *   Songs
     */

    public GenericArray<Objects.Song> get_songs_collection () {
        return query_songs ("ORDER BY date_added IS NULL, date_added DESC, position", null, null);
    }

    public GenericArray<Objects.Song> get_artist_songs (string artist) {
        return query_songs ("WHERE artist = $artist ORDER BY album, disc_number, track_number", artist, null);
    }

    public GenericArray<Objects.Song> get_album_songs (string artist, string album) {
        return query_songs ("WHERE artist = $artist AND album = $album ORDER BY disc_number, track_number",
            artist, album);
    }

    // The API has no "changed since", so every sync replaces the whole table in one transaction.
    public void replace_songs (GenericArray<Objects.Song> songs) {
        if (!is_opened) {
            return;
        }

        Sqlite.Statement stmt;

        db.exec ("BEGIN TRANSACTION;", null, out errormsg);
        db.exec ("DELETE FROM Songs;", null, out errormsg);

        sql = """
            INSERT OR REPLACE INTO Songs (id, catalog_id, title, artist, album, duration_ms,
                track_number, disc_number, artwork_url, date_added, position, release_date)
            VALUES ($id, $catalog_id, $title, $artist, $album, $duration_ms,
                $track_number, $disc_number, $artwork_url, $date_added, $position, $release_date);
        """;

        db.prepare_v2 (sql, sql.length, out stmt);

        bool failed = false;
        foreach (var song in songs) {
            set_parameter_str (stmt, "$id", song.id);
            set_parameter_str (stmt, "$catalog_id", song.catalog_id);
            set_parameter_str (stmt, "$title", song.title);
            set_parameter_str (stmt, "$artist", song.artist);
            set_parameter_str (stmt, "$album", song.album);
            set_parameter_int64 (stmt, "$duration_ms", song.duration_ms);
            set_parameter_int (stmt, "$track_number", song.track_number);
            set_parameter_int (stmt, "$disc_number", song.disc_number);
            set_parameter_str (stmt, "$artwork_url", song.artwork_url);
            set_parameter_str (stmt, "$date_added", song.date_added);
            set_parameter_int (stmt, "$position", song.position);
            set_parameter_str (stmt, "$release_date", song.release_date);

            if (stmt.step () != Sqlite.DONE) {
                warning ("Error: %d: %s", db.errcode (), db.errmsg ());
                failed = true;
                break;
            }

            stmt.reset ();
            stmt.clear_bindings ();
        }

        if (failed) {
            db.exec ("ROLLBACK;", null, out errormsg);
            return;
        }

        db.exec ("COMMIT;", null, out errormsg);
        songs_changed ();
    }

    public int get_songs_count () {
        return count ("SELECT COUNT (*) FROM Songs;");
    }

    private GenericArray<Objects.Song> query_songs (string clause, string? artist, string? album) {
        var return_value = new GenericArray<Objects.Song> ();
        if (!is_opened) {
            return return_value;
        }

        Sqlite.Statement stmt;

        sql = "SELECT %s FROM Songs %s;".printf (SONG_COLUMNS, clause);

        db.prepare_v2 (sql, sql.length, out stmt);
        set_parameter_str (stmt, "$artist", artist);
        set_parameter_str (stmt, "$album", album);

        while (stmt.step () == Sqlite.ROW) {
            return_value.add (_fill_song (stmt));
        }

        return return_value;
    }

    public Objects.Song _fill_song (Sqlite.Statement stmt) {
        Objects.Song return_value = new Objects.Song ();
        return_value.id = stmt.column_text (0);
        return_value.catalog_id = stmt.column_text (1);
        return_value.title = stmt.column_text (2);
        return_value.artist = stmt.column_text (3);
        return_value.album = stmt.column_text (4);
        return_value.duration_ms = stmt.column_int64 (5);
        return_value.track_number = stmt.column_int (6);
        return_value.disc_number = stmt.column_int (7);
        return_value.artwork_url = stmt.column_text (8);
        return_value.date_added = stmt.column_text (9);
        return_value.position = stmt.column_int (10);
        return_value.release_date = stmt.column_text (11);

        return return_value;
    }

    /*
     *   Artists, grouped from Songs
     */

    public GenericArray<Objects.Artist> get_artists () {
        return query_artists ("", null);
    }

    public Objects.Artist? get_artist (string name) {
        var artists = query_artists ("AND artist = $artist", name);
        return artists.length > 0 ? artists[0] : null;
    }

    public int get_artists_count () {
        return count ("SELECT COUNT (DISTINCT artist) FROM Songs WHERE artist IS NOT NULL AND artist != '';");
    }

    // With a single max () in the query, SQLite takes the bare artwork_url from the newest song.
    private GenericArray<Objects.Artist> query_artists (string condition, string? artist) {
        var return_value = new GenericArray<Objects.Artist> ();
        if (!is_opened) {
            return return_value;
        }

        Sqlite.Statement stmt;

        sql = """
            SELECT artist, COUNT (*), COUNT (DISTINCT album), artwork_url, MAX (date_added)
            FROM Songs
            WHERE artist IS NOT NULL AND artist != '' %s
            GROUP BY artist;
        """.printf (condition);

        db.prepare_v2 (sql, sql.length, out stmt);
        set_parameter_str (stmt, "$artist", artist);

        while (stmt.step () == Sqlite.ROW) {
            var item = new Objects.Artist ();
            item.name = stmt.column_text (0);
            item.song_count = stmt.column_int (1);
            item.album_count = stmt.column_int (2);
            item.artwork_url = stmt.column_text (3);
            return_value.add (item);
        }

        return return_value;
    }

    /*
     *   Albums, grouped from Songs
     */

    public GenericArray<Objects.Album> get_albums () {
        return query_albums ("", null, null);
    }

    public GenericArray<Objects.Album> get_artist_albums (string artist) {
        return query_albums ("AND artist = $artist", artist, null);
    }

    public Objects.Album? get_album (string artist, string album) {
        var albums = query_albums ("AND artist = $artist AND album = $album", artist, album);
        return albums.length > 0 ? albums[0] : null;
    }

    public int get_albums_count () {
        return count ("SELECT COUNT (*) FROM (%s GROUP BY artist, album);".printf (ALBUM_GROUP));
    }

    // Every track of an album shares its artwork, so any row's artwork_url will do.
    private GenericArray<Objects.Album> query_albums (string condition, string? artist, string? album) {
        var return_value = new GenericArray<Objects.Album> ();
        if (!is_opened) {
            return return_value;
        }

        Sqlite.Statement stmt;

        sql = "%s %s GROUP BY artist, album ORDER BY MAX (date_added) DESC;".printf (ALBUM_GROUP, condition);

        db.prepare_v2 (sql, sql.length, out stmt);
        set_parameter_str (stmt, "$artist", artist);
        set_parameter_str (stmt, "$album", album);

        while (stmt.step () == Sqlite.ROW) {
            var item = new Objects.Album ();
            item.title = stmt.column_text (0);
            item.artist = stmt.column_text (1);
            item.song_count = stmt.column_int (2);
            item.artwork_url = stmt.column_text (3);
            item.date_added = stmt.column_text (4);
            item.release_date = stmt.column_text (5);
            item.duration_ms = stmt.column_int64 (6);
            return_value.add (item);
        }

        return return_value;
    }

    private int count (string query) {
        if (!is_opened) {
            return 0;
        }

        Sqlite.Statement stmt;

        sql = query;
        db.prepare_v2 (sql, sql.length, out stmt);

        if (stmt.step () == Sqlite.ROW) {
            return stmt.column_int (0);
        }

        return 0;
    }

    private void set_parameter_int (Sqlite.Statement? stmt, string par, int val) {
        int par_position = stmt.bind_parameter_index (par);
        if (par_position == 0) {
            warning ("bind parameter not found: %s", par);
            return;
        }
        stmt.bind_int (par_position, val);
    }

    private void set_parameter_int64 (Sqlite.Statement? stmt, string par, int64 val) {
        int par_position = stmt.bind_parameter_index (par);
        if (par_position == 0) {
            warning ("bind parameter not found: %s", par);
            return;
        }
        stmt.bind_int64 (par_position, val);
    }

    // Parameters missing from the statement are skipped, so shared queries can bind optionally.
    private void set_parameter_str (Sqlite.Statement? stmt, string par, string? val) {
        if (val == null) {
            return;
        }

        int par_position = stmt.bind_parameter_index (par);
        if (par_position == 0) {
            return;
        }
        stmt.bind_text (par_position, val);
    }
}
