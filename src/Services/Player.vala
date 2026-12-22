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
    public double position { get; private set; default = 0; }
    public double duration { get; private set; default = 0; }

    public signal void error (string message);
    public signal void seeked (double position);
    public signal void track_changed ();

    private Byte.Engine engine;

    public Player (Byte.Engine engine) {
        this.engine = engine;
        engine.bridge_event.connect (on_bridge_event);

        // Any state change other than READY means Chrome was restarted and playback stopped.
        engine.notify["state"].connect (() => {
            if (engine.state != Byte.EngineState.READY) {
                has_track = false;
                playing = false;
                loading = false;
            }
        });
    }

    public void play_from (ListModel songs, uint position) {
        var song = (Objects.Song?) songs.get_item (position);
        if (song == null) {
            return;
        }

        var queue = new GenericArray<Objects.Song> ();
        uint end = uint.min (songs.get_n_items (), position + QUEUE_LIMIT);
        for (uint i = position; i < end; i++) {
            queue.add ((Objects.Song) songs.get_item (i));
        }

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
