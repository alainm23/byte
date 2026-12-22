/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.Database : Object {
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
                position        INTEGER
            );
        """;

        if (db.exec (sql, null, out errormsg) != Sqlite.OK) {
            warning (errormsg);
        }
    }

    private void create_indexes () {
        sql = """
            CREATE INDEX IF NOT EXISTS idx_songs_date_added ON Songs (date_added DESC);
        """;

        if (db.exec (sql, null, out errormsg) != Sqlite.OK) {
            warning (errormsg);
        }
    }

    /*
     *   Songs
     */

    public GenericArray<Objects.Song> get_songs_collection () {
        var return_value = new GenericArray<Objects.Song> ();
        if (!is_opened) {
            return return_value;
        }

        Sqlite.Statement stmt;

        sql = """
            SELECT id, catalog_id, title, artist, album, duration_ms, track_number,
                disc_number, artwork_url, date_added, position
            FROM Songs
            ORDER BY date_added IS NULL, date_added DESC, position;
        """;

        db.prepare_v2 (sql, sql.length, out stmt);

        while (stmt.step () == Sqlite.ROW) {
            return_value.add (_fill_song (stmt));
        }

        return return_value;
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
                track_number, disc_number, artwork_url, date_added, position)
            VALUES ($id, $catalog_id, $title, $artist, $album, $duration_ms,
                $track_number, $disc_number, $artwork_url, $date_added, $position);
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
        if (!is_opened) {
            return 0;
        }

        Sqlite.Statement stmt;

        sql = """
            SELECT COUNT (*) FROM Songs;
        """;

        db.prepare_v2 (sql, sql.length, out stmt);

        if (stmt.step () == Sqlite.ROW) {
            return stmt.column_int (0);
        }

        return 0;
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

        return return_value;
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

    private void set_parameter_str (Sqlite.Statement? stmt, string par, string? val) {
        if (val == null) {
            return;
        }

        int par_position = stmt.bind_parameter_index (par);
        if (par_position == 0) {
            warning ("bind parameter not found: %s", par);
            return;
        }
        stmt.bind_text (par_position, val);
    }
}
