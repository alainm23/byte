/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.Player : Object {
    // Keeps the setQueue call small; the whole library would be thousands of ids.
    private const uint QUEUE_LIMIT = 100;

    public bool has_track { get; private set; default = false; }
    public string title { get; private set; default = ""; }
    public string artist { get; private set; default = ""; }
    public string album { get; private set; default = ""; }
    public string? artwork_url { get; private set; default = null; }
    public bool playing { get; private set; default = false; }
    public bool loading { get; private set; default = false; }
    public bool shuffle { get; set; default = false; }

    // MusicKit reports the item under the id it was queued with, a catalog or a library one,
    // so both are kept to recognize the song in the library.
    public string? current_id { get; private set; default = null; }
    public string? current_catalog_id { get; private set; default = null; }
    public double position { get; private set; default = 0; }
    public double duration { get; private set; default = 0; }

    public signal void error (string message);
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

        // Any state change other than READY means Chrome was restarted and playback stopped.
        engine.notify["state"].connect (() => {
            if (engine.state != Byte.EngineState.READY) {
                current_id = null;
                current_catalog_id = null;
                has_track = false;
                playing = false;
                loading = false;
            }
        });
    }

    public void play_from (ListModel songs, uint position) {
        if (position >= songs.get_n_items ()) {
            return;
        }

        start (shuffle ? shuffled_queue (songs, position) : ordered_queue (songs, position));
    }

    public void play_all (ListModel songs, bool shuffled) {
        uint count = songs.get_n_items ();
        if (count == 0) {
            return;
        }

        shuffle = shuffled;
        play_from (songs, shuffled ? (uint) Random.int_range (0, (int32) count) : 0);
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

    private void start (GenericArray<Objects.Song> queue) {
        var song = queue[0];
        current_id = song.id;
        current_catalog_id = song.catalog_id;

        title = song.title;
        artist = song.artist ?? "";
        album = song.album ?? "";
        artwork_url = song.artwork_url;
        this.position = 0;
        duration = song.duration_ms / 1000.0;
        has_track = true;
        loading = true;

        engine.play_songs.begin (queue, 0, (obj, res) => {
            try {
                engine.play_songs.end (res);
            } catch (Error e) {
                warning ("Playback failed: %s", e.message);
                loading = false;
                error (_("Could not play this song"));
            }
        });
    }

    public void toggle () {
        send_control ("toggle");
    }

    public void play () {
        send_control ("play");
    }

    public void pause () {
        send_control ("pause");
    }

    public void next () {
        send_control ("next");
    }

    public void previous () {
        send_control ("previous");
    }

    public void seek (double seconds) {
        position = seconds.clamp (0, duration);
        seeked (position);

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
        // The real track is only known once MusicKit reports it.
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

        engine.play_item.begin (item.kind, item.id, (obj, res) => {
            try {
                engine.play_item.end (res);
            } catch (Error e) {
                warning ("Playback failed: %s", e.message);
                loading = false;
                error (_("Could not play this item"));
            }
        });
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

    private void on_bridge_event (string name, Json.Object? data) {
        if (data == null) {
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
