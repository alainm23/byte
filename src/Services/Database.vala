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

    private GenericSet<string> favorite_ids = new GenericSet<string> (str_hash, str_equal);

    private Sqlite.Database db;
    private string db_path;
    private string errormsg;
    private string sql;

    public bool is_opened { get; private set; default = false; }

    public signal void songs_changed ();
    public signal void favorites_changed ();
    public signal void playlists_changed ();
    public signal void playlist_tracks_changed (string playlist_id);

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
        load_favorites ();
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
                release_date    TEXT,
                favorite        INTEGER DEFAULT 0
            );
        """;

        if (db.exec (sql, null, out errormsg) != Sqlite.OK) {
            warning (errormsg);
        }

        sql = """
            CREATE TABLE IF NOT EXISTS PlaylistTracks (
                playlist_id     TEXT NOT NULL,
                position        INTEGER NOT NULL,
                id              TEXT NOT NULL,
                catalog_id      TEXT,
                title           TEXT NOT NULL,
                artist          TEXT,
                album           TEXT,
                duration_ms     INTEGER,
                track_number    INTEGER,
                disc_number     INTEGER,
                artwork_url     TEXT,
                release_date    TEXT,
                PRIMARY KEY (playlist_id, position)
            );
        """;

        if (db.exec (sql, null, out errormsg) != Sqlite.OK) {
            warning (errormsg);
        }

        sql = """
            CREATE TABLE IF NOT EXISTS Playlists (
                id              TEXT PRIMARY KEY,
                name            TEXT NOT NULL,
                description     TEXT,
                artwork_url     TEXT,
                date_added      TEXT,
                position        INTEGER
            );
        """;

        if (db.exec (sql, null, out errormsg) != Sqlite.OK) {
            warning (errormsg);
        }
    }

    private void patch_database () {
        add_column ("Songs", "release_date", "TEXT");
        add_column ("Songs", "favorite", "INTEGER DEFAULT 0");
        add_column ("Playlists", "can_edit", "INTEGER DEFAULT 0");
        add_column ("Playlists", "global_id", "TEXT");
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

    public GenericArray<Objects.Song> get_recent_songs (int limit) {
        return query_songs ("ORDER BY date_added IS NULL, date_added DESC, album, disc_number, track_number LIMIT %d"
            .printf (limit), null, null);
    }

    public GenericArray<Objects.Song> get_artist_songs (string artist) {
        return query_songs ("WHERE artist = $artist ORDER BY album, disc_number, track_number", artist, null);
    }

    public GenericArray<Objects.Song> get_album_songs (string artist, string album) {
        return query_songs ("WHERE artist = $artist AND album = $album ORDER BY disc_number, track_number",
            artist, album);
    }

    public void add_song (Objects.Song song) {
        if (!is_opened) {
            return;
        }

        Sqlite.Statement stmt;
        sql = """
            INSERT OR REPLACE INTO Songs (id, catalog_id, title, artist, album, duration_ms,
                track_number, disc_number, artwork_url, date_added, position, release_date, favorite)
            VALUES ($id, $catalog_id, $title, $artist, $album, $duration_ms,
                $track_number, $disc_number, $artwork_url, $date_added, $position, $release_date, $favorite);
        """;
        db.prepare_v2 (sql, sql.length, out stmt);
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
        set_parameter_int (stmt, "$favorite", song.favorite ? 1 : 0);

        if (stmt.step () != Sqlite.DONE) {
            warning ("Error: %d: %s", db.errcode (), db.errmsg ());
            return;
        }

        load_favorites ();
        songs_changed ();
    }

    public void replace_songs (GenericArray<Objects.Song> songs) {
        if (!is_opened) {
            return;
        }

        Sqlite.Statement stmt;

        db.exec ("BEGIN TRANSACTION;", null, out errormsg);
        db.exec ("DELETE FROM Songs;", null, out errormsg);

        sql = """
            INSERT OR REPLACE INTO Songs (id, catalog_id, title, artist, album, duration_ms,
                track_number, disc_number, artwork_url, date_added, position, release_date, favorite)
            VALUES ($id, $catalog_id, $title, $artist, $album, $duration_ms,
                $track_number, $disc_number, $artwork_url, $date_added, $position, $release_date, $favorite);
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
            set_parameter_int (stmt, "$favorite", song.favorite ? 1 : 0);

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
        load_favorites ();
        songs_changed ();
    }

    public void remove_song (string id) {
        if (!is_opened) {
            return;
        }

        foreach (unowned string table in new string[] { "Songs", "PlaylistTracks" }) {
            Sqlite.Statement stmt;

            sql = "DELETE FROM %s WHERE id = $id;".printf (table);
            db.prepare_v2 (sql, sql.length, out stmt);
            set_parameter_str (stmt, "$id", id);
            stmt.step ();
        }

        load_favorites ();
        songs_changed ();
    }

    private GenericSet<string> added_catalog_ids = new GenericSet<string> (str_hash, str_equal);

    public void mark_added (string catalog_id) {
        added_catalog_ids.add (catalog_id);
    }

    public bool in_library (Objects.Song song) {
        if (song.id.has_prefix ("i.") || added_catalog_ids.contains (song.id)) {
            return true;
        }

        if (!is_opened) {
            return false;
        }

        Sqlite.Statement stmt;
        sql = "SELECT COUNT (*) FROM Songs WHERE id = $id OR catalog_id = $id;";
        db.prepare_v2 (sql, sql.length, out stmt);
        set_parameter_str (stmt, "$id", song.id);

        return stmt.step () == Sqlite.ROW && stmt.column_int (0) > 0;
    }

    public bool is_favorite (Objects.Song song) {
        return favorite_ids.contains (song.id) || (song.catalog_id != null && favorite_ids.contains (song.catalog_id));
    }

    public void mark_favorite (string? id, string? catalog_id, bool favorite) {
        update_favorite_id (id, favorite);
        update_favorite_id (catalog_id, favorite);

        if (is_opened) {
            Sqlite.Statement stmt;

            sql = "UPDATE Songs SET favorite = $favorite WHERE id = $id OR catalog_id = $catalog_id;";
            db.prepare_v2 (sql, sql.length, out stmt);
            set_parameter_int (stmt, "$favorite", favorite ? 1 : 0);
            set_parameter_str (stmt, "$id", id);
            set_parameter_str (stmt, "$catalog_id", catalog_id);
            stmt.step ();
        }

        favorites_changed ();
    }

    private void update_favorite_id (string? key, bool favorite) {
        if (key == null) {
            return;
        }

        if (favorite) {
            favorite_ids.add (key);
        } else {
            favorite_ids.remove (key);
        }
    }

    private void load_favorites () {
        favorite_ids.remove_all ();
        if (!is_opened) {
            return;
        }

        Sqlite.Statement stmt;

        sql = "SELECT id, catalog_id FROM Songs WHERE favorite = 1;";
        db.prepare_v2 (sql, sql.length, out stmt);

        while (stmt.step () == Sqlite.ROW) {
            favorite_ids.add (stmt.column_text (0));

            string? catalog_id = stmt.column_text (1);
            if (catalog_id != null) {
                favorite_ids.add (catalog_id);
            }
        }

        favorites_changed ();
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

    /*
     *   Playlists
     */

    public GenericArray<Objects.Playlist> get_playlists () {
        return query_playlists ("ORDER BY name COLLATE NOCASE", null);
    }

    public GenericArray<Objects.Playlist> get_editable_playlists () {
        return query_playlists ("WHERE can_edit = 1 ORDER BY name COLLATE NOCASE", null);
    }

    public Objects.Playlist? get_playlist (string id) {
        var playlists = query_playlists ("WHERE id = $id", id);
        return playlists.length > 0 ? playlists[0] : null;
    }

    private GenericArray<Objects.Playlist> query_playlists (string clause, string? id) {
        var return_value = new GenericArray<Objects.Playlist> ();
        if (!is_opened) {
            return return_value;
        }

        Sqlite.Statement stmt;

        sql = "SELECT id, name, description, artwork_url, date_added, position, can_edit, global_id FROM Playlists %s;"
            .printf (clause);

        db.prepare_v2 (sql, sql.length, out stmt);
        set_parameter_str (stmt, "$id", id);

        while (stmt.step () == Sqlite.ROW) {
            var playlist = new Objects.Playlist ();
            playlist.id = stmt.column_text (0);
            playlist.name = stmt.column_text (1);
            playlist.description = stmt.column_text (2);
            playlist.artwork_url = stmt.column_text (3);
            playlist.date_added = stmt.column_text (4);
            playlist.position = stmt.column_int (5);
            playlist.can_edit = stmt.column_int (6) == 1;
            playlist.global_id = stmt.column_text (7);
            return_value.add (playlist);
        }

        return return_value;
    }

    public void clear_all () {
        if (!is_opened) {
            return;
        }

        db.exec ("DELETE FROM Songs; DELETE FROM Playlists; DELETE FROM PlaylistTracks;", null, out errormsg);
        favorite_ids.remove_all ();
        added_catalog_ids.remove_all ();

        songs_changed ();
        playlists_changed ();
        favorites_changed ();
    }

    public void add_playlist (Objects.Playlist playlist) {
        if (!is_opened) {
            return;
        }

        Sqlite.Statement stmt;
        sql = """
            INSERT OR REPLACE INTO Playlists (id, name, description, artwork_url, date_added, position, can_edit,
                global_id)
            VALUES ($id, $name, $description, $artwork_url, $date_added, $position, $can_edit, $global_id);
        """;
        db.prepare_v2 (sql, sql.length, out stmt);
        set_parameter_str (stmt, "$id", playlist.id);
        set_parameter_str (stmt, "$name", playlist.name);
        set_parameter_str (stmt, "$description", playlist.description);
        set_parameter_str (stmt, "$artwork_url", playlist.artwork_url);
        set_parameter_str (stmt, "$date_added", playlist.date_added);
        set_parameter_int (stmt, "$position", playlist.position);
        set_parameter_int (stmt, "$can_edit", playlist.can_edit ? 1 : 0);
        set_parameter_str (stmt, "$global_id", playlist.global_id);

        if (stmt.step () != Sqlite.DONE) {
            warning ("Error: %d: %s", db.errcode (), db.errmsg ());
            return;
        }

        playlists_changed ();
    }

    public void remove_playlist (string id) {
        if (!is_opened) {
            return;
        }

        foreach (unowned string query in new string[] {
            "DELETE FROM Playlists WHERE id = $id;",
            "DELETE FROM PlaylistTracks WHERE playlist_id = $id;"
        }) {
            Sqlite.Statement stmt;
            sql = query;
            db.prepare_v2 (sql, sql.length, out stmt);
            set_parameter_str (stmt, "$id", id);
            stmt.step ();
        }

        playlists_changed ();
    }

    public void replace_playlists (GenericArray<Objects.Playlist> playlists) {
        if (!is_opened) {
            return;
        }

        Sqlite.Statement stmt;

        db.exec ("BEGIN TRANSACTION;", null, out errormsg);
        db.exec ("DELETE FROM Playlists;", null, out errormsg);

        sql = """
            INSERT OR REPLACE INTO Playlists (id, name, description, artwork_url, date_added, position, can_edit,
                global_id)
            VALUES ($id, $name, $description, $artwork_url, $date_added, $position, $can_edit, $global_id);
        """;

        db.prepare_v2 (sql, sql.length, out stmt);

        foreach (var playlist in playlists) {
            set_parameter_str (stmt, "$id", playlist.id);
            set_parameter_str (stmt, "$name", playlist.name);
            set_parameter_str (stmt, "$description", playlist.description);
            set_parameter_str (stmt, "$artwork_url", playlist.artwork_url);
            set_parameter_str (stmt, "$date_added", playlist.date_added);
            set_parameter_int (stmt, "$position", playlist.position);
            set_parameter_int (stmt, "$can_edit", playlist.can_edit ? 1 : 0);
            set_parameter_str (stmt, "$global_id", playlist.global_id);

            if (stmt.step () != Sqlite.DONE) {
                warning ("Error: %d: %s", db.errcode (), db.errmsg ());
                db.exec ("ROLLBACK;", null, out errormsg);
                return;
            }

            stmt.reset ();
            stmt.clear_bindings ();
        }

        db.exec ("DELETE FROM PlaylistTracks WHERE playlist_id NOT IN (SELECT id FROM Playlists);", null, out errormsg);
        db.exec ("COMMIT;", null, out errormsg);
        playlists_changed ();
    }

    public GenericArray<Objects.Song> get_playlist_songs (string playlist_id) {
        var return_value = new GenericArray<Objects.Song> ();
        if (!is_opened) {
            return return_value;
        }

        Sqlite.Statement stmt;

        sql = """
            SELECT id, catalog_id, title, artist, album, duration_ms, track_number,
                disc_number, artwork_url, NULL, position, release_date
            FROM PlaylistTracks
            WHERE playlist_id = $playlist_id
            ORDER BY position;
        """;

        db.prepare_v2 (sql, sql.length, out stmt);
        set_parameter_str (stmt, "$playlist_id", playlist_id);

        while (stmt.step () == Sqlite.ROW) {
            return_value.add (_fill_song (stmt));
        }

        return return_value;
    }

    public void replace_playlist_tracks (string playlist_id, GenericArray<Objects.Song> songs) {
        if (!is_opened) {
            return;
        }

        Sqlite.Statement delete_stmt;
        Sqlite.Statement stmt;

        db.exec ("BEGIN TRANSACTION;", null, out errormsg);

        sql = "DELETE FROM PlaylistTracks WHERE playlist_id = $playlist_id;";
        db.prepare_v2 (sql, sql.length, out delete_stmt);
        set_parameter_str (delete_stmt, "$playlist_id", playlist_id);
        delete_stmt.step ();

        sql = """
            INSERT INTO PlaylistTracks (playlist_id, position, id, catalog_id, title, artist, album,
                duration_ms, track_number, disc_number, artwork_url, release_date)
            VALUES ($playlist_id, $position, $id, $catalog_id, $title, $artist, $album,
                $duration_ms, $track_number, $disc_number, $artwork_url, $release_date);
        """;

        db.prepare_v2 (sql, sql.length, out stmt);

        foreach (var song in songs) {
            set_parameter_str (stmt, "$playlist_id", playlist_id);
            set_parameter_int (stmt, "$position", song.position);
            set_parameter_str (stmt, "$id", song.id);
            set_parameter_str (stmt, "$catalog_id", song.catalog_id);
            set_parameter_str (stmt, "$title", song.title);
            set_parameter_str (stmt, "$artist", song.artist);
            set_parameter_str (stmt, "$album", song.album);
            set_parameter_int64 (stmt, "$duration_ms", song.duration_ms);
            set_parameter_int (stmt, "$track_number", song.track_number);
            set_parameter_int (stmt, "$disc_number", song.disc_number);
            set_parameter_str (stmt, "$artwork_url", song.artwork_url);
            set_parameter_str (stmt, "$release_date", song.release_date);

            if (stmt.step () != Sqlite.DONE) {
                warning ("Error: %d: %s", db.errcode (), db.errmsg ());
                db.exec ("ROLLBACK;", null, out errormsg);
                return;
            }

            stmt.reset ();
            stmt.clear_bindings ();
        }

        db.exec ("COMMIT;", null, out errormsg);
        playlist_tracks_changed (playlist_id);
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
