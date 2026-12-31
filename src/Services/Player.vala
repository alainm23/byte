/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.Player : Object {
    private const uint QUEUE_LIMIT = 100;

    public bool has_track { get; private set; default = false; }
    public string title { get; private set; default = ""; }
    public string artist { get; private set; default = ""; }
    public string album { get; private set; default = ""; }
    public string? artwork_url { get; private set; default = null; }
    public bool playing { get; private set; default = false; }
    public bool loading { get; private set; default = false; }
    public bool shuffle { get; set; default = false; }
    public string repeat_mode { get; set; default = "none"; }

    public GLib.ListStore queue { get; private set; default = new GLib.ListStore (typeof (Objects.QueueItem)); }

    public bool favorite { get; private set; default = false; }
    public bool can_favorite { get; private set; default = false; }

    public string? current_id { get; private set; default = null; }
    public string? current_catalog_id { get; private set; default = null; }
    public double position { get; private set; default = 0; }
    public double duration { get; private set; default = 0; }

    // Set when the queue starts from a playlist; the full player offers removing the song from it.
    public Objects.Playlist? source_playlist { get; private set; default = null; }

    private uint play_serial = 0;

    private GenericArray<Objects.Song>? session_queue = null;
    private Objects.MediaItem? session_item = null;

    private bool restored = false;
    private double restored_position = 0;

    public signal void error (string message);
    public signal void info (string message);
    public signal void seeked (double position);
    public signal void track_changed ();

    private Byte.Engine engine;

    private static Player? _instance;
    public static Player get_default () {
        if (_instance == null) {
            _instance = new Player ();
        }

        return _instance;
    }

    construct {
        engine = Byte.Engine.get_default ();
        engine.bridge_event.connect (on_bridge_event);

        Byte.Application.settings.bind ("shuffle", this, "shuffle", SettingsBindFlags.DEFAULT);
        Byte.Application.settings.bind ("repeat-mode", this, "repeat-mode", SettingsBindFlags.DEFAULT);
        notify["repeat-mode"].connect (apply_repeat);
        notify["current-id"].connect (load_favorite);

        engine.notify["state"].connect (() => {
            // Chrome restarts on every state but these, and the queue goes with it.
            if (engine.state != Byte.EngineState.READY && engine.state != Byte.EngineState.SIGNED_OUT) {
                restored = false;
                current_id = null;
                current_catalog_id = null;
                source_playlist = null;
                queue.remove_all ();
                has_track = false;
                playing = false;
                loading = false;
            }
        });

        restore_session ();
    }

    public void play_from (ListModel songs, uint position, Objects.Playlist? playlist = null) {
        if (position >= songs.get_n_items ()) {
            return;
        }

        source_playlist = playlist;

        start (shuffle ? shuffled_queue (songs, position) : ordered_queue (songs, position));
    }

    public void play_all (ListModel songs, bool shuffled, Objects.Playlist? playlist = null) {
        uint count = songs.get_n_items ();
        if (count == 0) {
            return;
        }

        shuffle = shuffled;
        play_from (songs, shuffled ? (uint) Random.int_range (0, (int32) count) : 0, playlist);
    }

    private static GenericArray<Objects.Song> ordered_queue (ListModel songs, uint position) {
        var queue = new GenericArray<Objects.Song> ();
        uint end = uint.min (songs.get_n_items (), position + QUEUE_LIMIT);
        for (uint i = position; i < end; i++) {
            queue.add ((Objects.Song) songs.get_item (i));
        }

        return queue;
    }

    private static GenericArray<Objects.Song> shuffled_queue (ListModel songs, uint first) {
        uint count = songs.get_n_items ();
        var indices = new uint[count];
        for (uint i = 0; i < count; i++) {
            indices[i] = i;
        }

        indices[first] = 0;
        indices[0] = first;

        var queue = new GenericArray<Objects.Song> ();
        queue.add ((Objects.Song) songs.get_item (first));

        uint end = uint.min (count, QUEUE_LIMIT);
        for (uint i = 1; i < end; i++) {
            uint j = (uint) Random.int_range ((int32) i, (int32) count);
            uint swap = indices[i];
            indices[i] = indices[j];
            indices[j] = swap;
            queue.add ((Objects.Song) songs.get_item (indices[i]));
        }

        return queue;
    }

    private void start (GenericArray<Objects.Song> queue, double start_position = 0) {
        restored = false;
        session_queue = queue;
        session_item = null;

        var song = queue[0];
        current_catalog_id = song.catalog_id;
        current_id = song.id;

        title = song.title;
        artist = song.artist ?? "";
        album = song.album ?? "";
        artwork_url = song.artwork_url;
        this.position = 0;
        duration = song.duration_ms / 1000.0;
        has_track = true;
        loading = true;

        play_queue.begin (queue, ++play_serial, start_position);
    }

    private async void play_queue (GenericArray<Objects.Song> queue, uint serial, double start_position) {
        yield engine.wait_until_connected ();
        if (serial != play_serial) {
            return;
        }

        try {
            yield engine.play_songs (queue, 0);
            apply_repeat ();
            refresh_queue ();

            if (start_position > 0) {
                yield engine.seek ((int) start_position);
            }
        } catch (Error e) {
            if (serial != play_serial) {
                return;
            }

            warning ("Playback failed: %s", e.message);
            loading = false;
            error (_("Could not play this song"));
        }
    }

    public void toggle () {
        if (restored) {
            resume_session ();
            return;
        }

        send_control ("toggle");
    }

    public void play () {
        if (restored) {
            resume_session ();
            return;
        }

        send_control ("play");
    }

    public void pause () {
        send_control ("pause");
    }

    public void next () {
        if (restored) {
            resume_session ();
            return;
        }

        send_control ("next");
    }

    public void previous () {
        if (restored) {
            restored_position = 0;
            resume_session ();
            return;
        }

        send_control ("previous");
    }

    public void cycle_repeat () {
        switch (repeat_mode) {
            case "none":
                repeat_mode = "all";
                break;
            case "all":
                repeat_mode = "one";
                break;
            default:
                repeat_mode = "none";
                break;
        }
    }

    private void apply_repeat () {
        if (!has_track) {
            return;
        }

        engine.set_repeat.begin (repeat_mode, (obj, res) => {
            try {
                engine.set_repeat.end (res);
            } catch (Error e) {
                warning ("Setting repeat failed: %s", e.message);
            }
        });
    }

    public void seek (double seconds) {
        position = seconds.clamp (0, duration);
        seeked (position);

        if (restored) {
            restored_position = position;
            return;
        }

        engine.seek.begin ((int) position, (obj, res) => {
            try {
                engine.seek.end (res);
            } catch (Error e) {
                warning ("Seek failed: %s", e.message);
                error (_("Playback control failed"));
            }
        });
    }

    public void play_item (Objects.MediaItem item) {
        restored = false;
        session_queue = null;
        session_item = item;
        source_playlist = null;
        current_id = null;
        current_catalog_id = null;
        title = item.title;
        artist = item.subtitle;
        album = "";
        artwork_url = item.artwork_url;
        position = 0;
        duration = 0;
        has_track = true;
        loading = true;

        play_media_item.begin (item, ++play_serial);
    }

    private async void play_media_item (Objects.MediaItem item, uint serial) {
        yield engine.wait_until_connected ();
        if (serial != play_serial) {
            return;
        }

        try {
            yield engine.play_item (item.kind, item.id);
            apply_repeat ();
            refresh_queue ();
        } catch (Error e) {
            if (serial != play_serial) {
                return;
            }

            warning ("Playback failed: %s", e.message);
            loading = false;
            error (_("Could not play this item"));
        }
    }

    private string? rating_id () {
        return current_catalog_id ?? current_id;
    }

    private void load_favorite () {
        favorite = false;
        can_favorite = false;

        string? id = rating_id ();
        if (id == null || engine.state != Byte.EngineState.READY) {
            return;
        }

        engine.is_favorite.begin (id, (obj, res) => {
            try {
                bool value = engine.is_favorite.end (res);
                if (rating_id () == id) {
                    favorite = value;
                    can_favorite = true;
                }
            } catch (Error e) {
                warning ("Reading the rating of %s failed: %s", id, e.message);
            }
        });
    }

    public void toggle_favorite () {
        string? id = rating_id ();
        if (id == null || !can_favorite) {
            return;
        }

        var database = Services.Database.get_default ();
        string? library_id = current_id;
        string? catalog_id = current_catalog_id;

        bool wanted = !favorite;
        favorite = wanted;
        database.mark_favorite (library_id, catalog_id, wanted);

        engine.set_favorite.begin (id, wanted, (obj, res) => {
            try {
                engine.set_favorite.end (res);
                info (wanted ? _("Added to Favorites") : _("Removed from Favorites"));
            } catch (Error e) {
                warning ("Rating %s failed: %s", id, e.message);
                database.mark_favorite (library_id, catalog_id, !wanted);
                if (rating_id () == id) {
                    favorite = !wanted;
                }
                error (wanted ? _("Could not add to favorites") : _("Could not remove from favorites"));
            }
        });
    }

    public void play_song (Objects.Song song) {
        var single = new GLib.ListStore (typeof (Objects.Song));
        single.append (song);
        play_from (single, 0);
    }

    public void play_next (Objects.Song song) {
        enqueue (song, true);
    }

    public void add_to_queue (Objects.Song song) {
        enqueue (song, false);
    }

    private void enqueue (Objects.Song song, bool next) {
        if (!has_track) {
            play_song (song);
            return;
        }

        engine.queue_song.begin (song.catalog_id ?? song.id, next, (obj, res) => {
            try {
                engine.queue_song.end (res);
                refresh_queue ();
            } catch (Error e) {
                warning ("Queueing %s failed: %s", song.title, e.message);
                error (_("Could not add to the queue"));
            }
        });
    }

    public async Objects.Playlist? create_playlist (string name, string description, Objects.Song? song) {
        Json.Object? created;
        try {
            created = yield engine.create_playlist (name, description, song != null ? song.id : null);
        } catch (Error e) {
            warning ("Creating the playlist %s failed: %s", name, e.message);
            error (_("Could not create the playlist"));
            return null;
        }

        var database = Services.Database.get_default ();
        var playlist = created != null ? Objects.Playlist.from_json (created, database.get_playlists ().length) : null;
        if (playlist == null) {
            warning ("Unexpected create playlist response for %s", name);
            error (_("Could not create the playlist"));
            return null;
        }

        if (playlist.name == "") {
            playlist.name = name;
        }
        playlist.can_edit = true;
        playlist.date_added = playlist.date_added ?? new DateTime.now_utc ().format_iso8601 ();
        database.add_playlist (playlist);

        info (_("Playlist Created"));
        return playlist;
    }

    public async bool update_playlist (Objects.Playlist playlist, string name, string description) {
        try {
            yield engine.update_playlist (playlist.id, name, description);
        } catch (Error e) {
            warning ("Updating the playlist %s failed: %s", playlist.name, e.message);
            error (_("Could not save the playlist"));
            return false;
        }

        playlist.name = name;
        playlist.description = description != "" ? description : null;
        Services.Database.get_default ().add_playlist (playlist);

        info (_("Playlist Saved"));
        return true;
    }

    public async bool delete_playlist (Objects.Playlist playlist) {
        try {
            yield engine.delete_playlist (playlist.id);
        } catch (Error e) {
            warning ("Deleting the playlist %s failed: %s", playlist.name, e.message);
            error (_("Could not delete the playlist"));
            return false;
        }

        if (source_playlist != null && source_playlist.id == playlist.id) {
            source_playlist = null;
        }
        Services.Database.get_default ().remove_playlist (playlist.id);

        info (_("Playlist Deleted"));
        return true;
    }

    public void add_to_playlist (Objects.Song song, Objects.Playlist playlist) {
        engine.add_to_playlist.begin (playlist.id, song.id, (obj, res) => {
            try {
                engine.add_to_playlist.end (res);
                info (_("Added to “%s”").printf (playlist.name));
            } catch (Error e) {
                warning ("Adding %s to %s failed: %s", song.title, playlist.name, e.message);
                error (_("Could not add to the playlist"));
            }
        });
    }

    public async bool playlist_contains (Objects.Song song, Objects.Playlist playlist) {
        foreach (var track in yield refresh_playlist (playlist)) {
            if (same_song (track, song)) {
                return true;
            }
        }

        return false;
    }

    public void remove_from_playlist (Objects.Song song, Objects.Playlist playlist) {
        engine.remove_from_playlist.begin (playlist.id, song.id, (obj, res) => {
            try {
                engine.remove_from_playlist.end (res);
                info (_("Removed from “%s”").printf (playlist.name));
                refresh_playlist.begin (playlist);
            } catch (Error e) {
                warning ("Removing %s from %s failed: %s", song.title, playlist.name, e.message);
                error (_("Could not remove from the playlist"));
            }
        });
    }

    private async GenericArray<Objects.Song> refresh_playlist (Objects.Playlist playlist) {
        var database = Services.Database.get_default ();
        GenericArray<Objects.Song> tracks;

        try {
            var items = yield engine.fetch_playlist_tracks (playlist.id);
            tracks = new GenericArray<Objects.Song> ();
            int position = 0;
            foreach (var element in items.get_elements ()) {
                if (element.get_node_type () != Json.NodeType.OBJECT) {
                    continue;
                }

                var track = Objects.Song.from_json (element.get_object (), position);
                if (track != null) {
                    tracks.add (track);
                    position++;
                }
            }

            database.replace_playlist_tracks (playlist.id, tracks);
        } catch (Error e) {
            warning ("Reading %s failed: %s", playlist.name, e.message);
            tracks = database.get_playlist_songs (playlist.id);
        }

        return tracks;
    }

    public static bool same_song (Objects.Song a, Objects.Song b) {
        if (a.id == b.id) {
            return true;
        }

        string? a_catalog = a.catalog_id ?? (a.id.has_prefix ("i.") ? null : a.id);
        string? b_catalog = b.catalog_id ?? (b.id.has_prefix ("i.") ? null : b.id);
        return a_catalog != null && a_catalog == b_catalog;
    }

    // Library playlists only have a page when shared to the profile; catalog ones always do.
    public string? playlist_link (Objects.Playlist playlist) {
        string? catalog_id = playlist.global_id;
        if (catalog_id == null && playlist.id.has_prefix ("pl.")) {
            catalog_id = playlist.id;
        }

        if (catalog_id == null) {
            return null;
        }

        return "https://music.apple.com/%s/playlist/%s".printf (engine.storefront, catalog_id);
    }

    // Uploaded songs have no catalog page.
    public string? song_link (Objects.Song song) {
        string? catalog_id = song.catalog_id;
        if (catalog_id == null && !song.id.has_prefix ("i.")) {
            catalog_id = song.id;
        }

        if (catalog_id == null) {
            return null;
        }

        return "https://music.apple.com/%s/song/%s".printf (engine.storefront, catalog_id);
    }

    private async void store_library_song (string catalog_id, Objects.Song song) {
        var database = Services.Database.get_default ();
        string added_at = new DateTime.now_utc ().format_iso8601 ();
        int position = database.get_songs_count ();

        var provisional = new Objects.Song () {
            id = catalog_id,
            catalog_id = catalog_id,
            title = song.title,
            artist = song.artist,
            album = song.album,
            duration_ms = song.duration_ms,
            track_number = song.track_number,
            disc_number = song.disc_number,
            artwork_url = song.artwork_url,
            release_date = song.release_date,
            date_added = added_at,
            position = position
        };
        database.add_song (provisional);

        Objects.Song? library_song = null;
        try {
            var json = yield engine.fetch_library_song (catalog_id);
            if (json != null) {
                library_song = Objects.Song.from_json (json, position);
            }
        } catch (Error e) {
            warning ("Reading the library copy of %s failed: %s", song.title, e.message);
        }

        if (library_song == null) {
            warning ("The library copy of %s is not available yet", song.title);
            return;
        }

        library_song.catalog_id = library_song.catalog_id ?? catalog_id;
        library_song.artwork_url = library_song.artwork_url ?? song.artwork_url;
        library_song.date_added = added_at;

        database.remove_song (catalog_id);
        database.add_song (library_song);
    }

    public void add_to_library (Objects.Song song) {
        string catalog_id = song.catalog_id ?? song.id;

        engine.add_song.begin (catalog_id, (obj, res) => {
            try {
                engine.add_song.end (res);
                Services.Database.get_default ().mark_added (catalog_id);
                info (_("Added to Library"));
                store_library_song.begin (catalog_id, song);
            } catch (Error e) {
                warning ("Adding %s to the library failed: %s", song.title, e.message);
                error (_("Could not add to the library"));
            }
        });
    }

    public void remove_from_library (Objects.Song song) {
        engine.remove_song.begin (song.id, (obj, res) => {
            try {
                engine.remove_song.end (res);
                Services.Database.get_default ().remove_song (song.id);
                info (_("Removed from Library"));
            } catch (Error e) {
                warning ("Removing %s from the library failed: %s", song.title, e.message);
                error (_("Could not remove from the library"));
            }
        });
    }

    public void set_song_favorite (Objects.Song song, bool wanted) {
        var database = Services.Database.get_default ();
        database.mark_favorite (song.id, song.catalog_id, wanted);
        if (is_current (song)) {
            favorite = wanted;
        }

        engine.set_favorite.begin (song.catalog_id ?? song.id, wanted, (obj, res) => {
            try {
                engine.set_favorite.end (res);
                info (wanted ? _("Added to Favorites") : _("Removed from Favorites"));
            } catch (Error e) {
                warning ("Rating %s failed: %s", song.title, e.message);
                database.mark_favorite (song.id, song.catalog_id, !wanted);
                if (is_current (song)) {
                    favorite = !wanted;
                }
                error (wanted ? _("Could not add to favorites") : _("Could not remove from favorites"));
            }
        });
    }

    public void remove_from_queue (Objects.QueueItem item) {
        engine.remove_queue_item.begin (item.index, (obj, res) => {
            try {
                var data = engine.remove_queue_item.end (res);
                if (data != null) {
                    update_queue (data);
                }
            } catch (Error e) {
                warning ("Removing %s from the queue failed: %s", item.title, e.message);
                error (_("Could not remove from the queue"));
            }
        });
    }

    public void move_to_next (Objects.QueueItem item) {
        engine.move_queue_item_next.begin (item.index, (obj, res) => {
            try {
                var data = engine.move_queue_item_next.end (res);
                if (data != null) {
                    update_queue (data);
                }
            } catch (Error e) {
                warning ("Moving %s in the queue failed: %s", item.title, e.message);
                error (_("Could not move the song"));
            }
        });
    }

    public void jump_to (Objects.QueueItem item) {
        engine.jump_to.begin (item.index, (obj, res) => {
            try {
                engine.jump_to.end (res);
            } catch (Error e) {
                warning ("Jumping in the queue failed: %s", e.message);
                error (_("Playback control failed"));
            }
        });
    }

    private void refresh_queue () {
        engine.fetch_queue.begin ((obj, res) => {
            try {
                var data = engine.fetch_queue.end (res);
                if (data != null) {
                    update_queue (data);
                }
            } catch (Error e) {
                warning ("Reading the queue failed: %s", e.message);
            }
        });
    }

    private void update_queue (Json.Object data) {
        if (!data.has_member ("items") || data.get_member ("items").get_node_type () != Json.NodeType.ARRAY) {
            return;
        }

        var items = data.get_array_member ("items");
        Object[] upcoming = new Object[items.get_length ()];
        int count = 0;
        foreach (var element in items.get_elements ()) {
            if (element.get_node_type () == Json.NodeType.OBJECT) {
                upcoming[count++] = Objects.QueueItem.from_json (element.get_object ());
            }
        }
        upcoming.resize (count);

        queue.splice (0, queue.get_n_items (), upcoming);
    }

    public bool is_current (Objects.Song song) {
        if (!has_track || current_id == null) {
            return false;
        }

        return matches_current (song.id) || (song.catalog_id != null && matches_current (song.catalog_id));
    }

    private bool matches_current (string id) {
        return id == current_id || id == current_catalog_id;
    }

    private void send_control (string action) {

        engine.control.begin (action, (obj, res) => {
            try {
                engine.control.end (res);
            } catch (Error e) {
                warning ("Playback control '%s' failed: %s", action, e.message);
                error (_("Playback control failed"));
            }
        });
    }

    private static string session_path () {
        return Path.build_filename (
            Environment.get_user_cache_dir (), Byte.Config.APPLICATION_ID, "last-session.json"
        );
    }

    public void save_session () {
        var root = new Json.Object ();

        if (has_track && session_queue != null && session_queue.length > 0) {
            int index = 0;
            for (int i = 0; i < session_queue.length; i++) {
                if (is_current (session_queue[i])) {
                    index = i;
                    break;
                }
            }

            var songs = new Json.Array ();
            for (int i = index; i < session_queue.length; i++) {
                songs.add_object_element (song_to_json (session_queue[i]));
            }

            root.set_string_member ("kind", "songs");
            root.set_array_member ("songs", songs);
            if (source_playlist != null) {
                root.set_string_member ("playlist", source_playlist.id);
            }
        } else if (has_track && session_item != null) {
            var item = new Json.Object ();
            item.set_string_member ("id", session_item.id);
            item.set_string_member ("kind", session_item.kind);
            item.set_string_member ("title", session_item.title);
            item.set_string_member ("subtitle", session_item.subtitle);
            if (session_item.artwork_url != null) {
                item.set_string_member ("artwork", session_item.artwork_url);
            }

            root.set_string_member ("kind", "item");
            root.set_object_member ("item", item);
        } else {
            clear_session ();
            return;
        }

        var node = new Json.Node (Json.NodeType.OBJECT);
        node.set_object (root);
        try {
            DirUtils.create_with_parents (Path.get_dirname (session_path ()), 0700);
            FileUtils.set_contents (session_path (), Json.to_string (node, false));
        } catch (Error e) {
            warning ("Could not save the playback session: %s", e.message);
        }
    }

    public void clear_session () {
        FileUtils.remove (session_path ());
    }

    private void restore_session () {
        Json.Object root;
        try {
            string contents;
            FileUtils.get_contents (session_path (), out contents);
            var parser = new Json.Parser ();
            parser.load_from_data (contents, -1);
            if (parser.get_root () == null || parser.get_root ().get_node_type () != Json.NodeType.OBJECT) {
                return;
            }
            root = parser.get_root ().get_object ();
        } catch (Error e) {
            return;
        }

        string kind = root.get_string_member_with_default ("kind", "");
        if (kind == "songs" && root.has_member ("songs")) {
            var songs = new GenericArray<Objects.Song> ();
            foreach (var element in root.get_array_member ("songs").get_elements ()) {
                if (element.get_node_type () == Json.NodeType.OBJECT) {
                    songs.add (song_from_json (element.get_object ()));
                }
            }

            if (songs.length == 0) {
                return;
            }

            var song = songs[0];
            session_queue = songs;
            current_catalog_id = song.catalog_id;
            current_id = song.id;
            title = song.title;
            artist = song.artist ?? "";
            album = song.album ?? "";
            artwork_url = song.artwork_url;
            duration = song.duration_ms / 1000.0;
            restored_position = 0;
            position = 0;

            string playlist_id = root.get_string_member_with_default ("playlist", "");
            source_playlist = playlist_id != "" ? Services.Database.get_default ().get_playlist (playlist_id) : null;
        } else if (kind == "item" && root.has_member ("item")) {
            var json = root.get_object_member ("item");
            session_item = new Objects.MediaItem () {
                id = json.get_string_member_with_default ("id", ""),
                kind = json.get_string_member_with_default ("kind", ""),
                title = json.get_string_member_with_default ("title", ""),
                subtitle = json.get_string_member_with_default ("subtitle", "")
            };
            string artwork = json.get_string_member_with_default ("artwork", "");
            session_item.artwork_url = artwork != "" ? artwork : null;

            if (session_item.id == "") {
                session_item = null;
                return;
            }

            title = session_item.title;
            artist = session_item.subtitle;
            album = "";
            artwork_url = session_item.artwork_url;
            duration = 0;
            position = 0;
            restored_position = 0;
        } else {
            return;
        }

        playing = false;
        loading = false;
        has_track = true;
        restored = true;
    }

    private void resume_session () {
        restored = false;

        if (session_queue != null && session_queue.length > 0) {
            start (session_queue, restored_position);
        } else if (session_item != null) {
            play_item (session_item);
        }
    }

    private static Json.Object song_to_json (Objects.Song song) {
        var json = new Json.Object ();
        json.set_string_member ("id", song.id);
        json.set_string_member ("title", song.title);
        json.set_int_member ("duration", song.duration_ms);
        json.set_int_member ("track", song.track_number);
        json.set_int_member ("disc", song.disc_number);

        if (song.catalog_id != null) {
            json.set_string_member ("catalog", song.catalog_id);
        }
        if (song.artist != null) {
            json.set_string_member ("artist", song.artist);
        }
        if (song.album != null) {
            json.set_string_member ("album", song.album);
        }
        if (song.artwork_url != null) {
            json.set_string_member ("artwork", song.artwork_url);
        }

        return json;
    }

    private static Objects.Song song_from_json (Json.Object json) {
        return new Objects.Song () {
            id = json.get_string_member_with_default ("id", ""),
            catalog_id = optional_string (json, "catalog"),
            title = json.get_string_member_with_default ("title", ""),
            artist = optional_string (json, "artist"),
            album = optional_string (json, "album"),
            artwork_url = optional_string (json, "artwork"),
            duration_ms = json.get_int_member_with_default ("duration", 0),
            track_number = (int) json.get_int_member_with_default ("track", 0),
            disc_number = (int) json.get_int_member_with_default ("disc", 0)
        };
    }

    private static string? optional_string (Json.Object json, string member) {
        string value = json.get_string_member_with_default (member, "");
        return value != "" ? value : null;
    }

    private void on_bridge_event (string name, Json.Object? data) {
        if (data == null) {
            return;
        }

        if (name == "queueChanged") {
            update_queue (data);
            return;
        }

        if (name == "playbackTimeDidChange") {
            update_time (data);
            return;
        }

        if (name != "playbackStateDidChange" && name != "nowPlayingItemDidChange") {
            return;
        }

        string state = get_string (data, "state") ?? "none";
        playing = state == "playing";
        loading = state == "loading" || state == "waiting" || state == "stalled" || state == "seeking";

        string? new_title = get_string (data, "title");
        if (new_title != null) {
            string? new_artwork = get_string (data, "artwork");
            if (new_artwork != null) {
                artwork_url = new_artwork;
            } else if (new_title != title) {
                artwork_url = null;
            }

            title = new_title;
            artist = get_string (data, "artist") ?? "";
            album = get_string (data, "album") ?? "";

            string? new_id = get_string (data, "id");
            if (new_id != null) {
                current_catalog_id = get_string (data, "catalogId");
                current_id = new_id;
            }

            if (name == "nowPlayingItemDidChange") {
                track_changed ();
            }
        }

        update_time (data);
    }

    private void update_time (Json.Object data) {
        double new_duration = data.get_double_member_with_default ("duration", 0);
        if (new_duration > 0) {
            duration = new_duration;
        }

        position = data.get_double_member_with_default ("position", position);
    }

    private static string? get_string (Json.Object json, string member) {
        if (!json.has_member (member)) {
            return null;
        }

        var node = json.get_member (member);
        return node.get_value_type () == typeof (string) ? node.get_string () : null;
    }
}
