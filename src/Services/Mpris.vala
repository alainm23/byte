/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.Mpris : Object {
    public const string OBJECT_PATH = "/org/mpris/MediaPlayer2";
    private const string BUS_NAME = "org.mpris.MediaPlayer2.byte";

    private Gtk.Application application;
    private Player player;
    private MprisRoot? root = null;
    private MprisPlayer? mpris_player = null;

    public Mpris (Gtk.Application application, Player player) {
        this.application = application;
        this.player = player;
    }

    public void start () {
        Bus.own_name (
            BusType.SESSION, BUS_NAME, BusNameOwnerFlags.NONE,
            on_bus_acquired,
            null,
            (connection, name) => warning ("Could not own the D-Bus name %s", name)
        );
    }

    private void on_bus_acquired (DBusConnection connection, string name) {
        root = new MprisRoot (application);
        mpris_player = new MprisPlayer (connection, player);

        try {
            connection.register_object (OBJECT_PATH, root);
            connection.register_object (OBJECT_PATH, mpris_player);
        } catch (IOError e) {
            warning ("Could not register the MPRIS objects: %s", e.message);
        }
    }
}

[DBus (name = "org.mpris.MediaPlayer2")]
public class Byte.Services.MprisRoot : Object {
    private Gtk.Application application;

    public MprisRoot (Gtk.Application application) {
        this.application = application;
    }

    public bool can_quit { get { return true; } }
    public bool can_raise { get { return true; } }
    public bool has_track_list { get { return false; } }
    public string identity { owned get { return "Byte"; } }
    public string desktop_entry { owned get { return Byte.Config.APPLICATION_ID; } }
    public string[] supported_uri_schemes { owned get { return {}; } }
    public string[] supported_mime_types { owned get { return {}; } }

    public void raise () throws DBusError, IOError {
        application.activate ();
    }

    public void quit () throws DBusError, IOError {
        // Closing the window shuts Chrome down gracefully; quitting directly would lose the session.
        var window = application.active_window;
        if (window != null) {
            window.close ();
        } else {
            application.quit ();
        }
    }
}

[DBus (name = "org.mpris.MediaPlayer2.Player")]
public class Byte.Services.MprisPlayer : Object {
    private const string INTERFACE_NAME = "org.mpris.MediaPlayer2.Player";
    private const string TRACK_PATH_PREFIX = "/io/github/alainm23/byte/Track/";
    private const int ARTWORK_SIZE = 512;

    private DBusConnection connection;
    private Player player;
    private HashTable<string, bool> pending = new HashTable<string, bool> (str_hash, str_equal);
    private uint flush_id = 0;
    private uint track_number = 0;

    public signal void seeked (int64 position);

    public MprisPlayer (DBusConnection connection, Player player) {
        this.connection = connection;
        this.player = player;

        player.notify.connect (on_player_notify);
        player.seeked.connect ((seconds) => seeked (to_usec (seconds)));
    }

    public string playback_status {
        owned get {
            if (!player.has_track) {
                return "Stopped";
            }

            return player.playing || player.loading ? "Playing" : "Paused";
        }
    }

    public double rate { get { return 1.0; } set {} }
    public double minimum_rate { get { return 1.0; } }
    public double maximum_rate { get { return 1.0; } }
    public double volume { get { return 1.0; } set {} }
    public int64 position { get { return to_usec (player.position); } }
    public bool can_go_next { get { return player.has_track; } }
    public bool can_go_previous { get { return player.has_track; } }
    public bool can_play { get { return player.has_track; } }
    public bool can_pause { get { return player.has_track; } }
    public bool can_seek { get { return player.has_track; } }
    public bool can_control { get { return true; } }

    public HashTable<string, Variant> metadata {
        owned get {
            var table = new HashTable<string, Variant> (str_hash, str_equal);
            if (!player.has_track) {
                return table;
            }

            table["mpris:trackid"] = new Variant.object_path (track_path ());
            table["xesam:title"] = new Variant.string (player.title);

            if (player.artist != "") {
                table["xesam:artist"] = new Variant.strv ({ player.artist });
            }

            if (player.album != "") {
                table["xesam:album"] = new Variant.string (player.album);
            }

            if (player.duration > 0) {
                table["mpris:length"] = new Variant.int64 (to_usec (player.duration));
            }

            if (player.artwork_url != null) {
                table["mpris:artUrl"] = new Variant.string (ArtworkCache.build_url (player.artwork_url, ARTWORK_SIZE));
            }

            return table;
        }
    }

    public void next () throws DBusError, IOError {
        if (player.has_track) {
            player.next ();
        }
    }

    public void previous () throws DBusError, IOError {
        if (player.has_track) {
            player.previous ();
        }
    }

    public void pause () throws DBusError, IOError {
        if (player.has_track) {
            player.pause ();
        }
    }

    public void play_pause () throws DBusError, IOError {
        if (player.has_track) {
            player.toggle ();
        }
    }

    public void stop () throws DBusError, IOError {
        pause ();
    }

    public void play () throws DBusError, IOError {
        if (player.has_track) {
            player.play ();
        }
    }

    public void seek (int64 offset) throws DBusError, IOError {
        if (player.has_track) {
            player.seek (player.position + offset / 1000000.0);
        }
    }

    [DBus (name = "SetPosition")]
    public void set_track_position (ObjectPath track_id, int64 position) throws DBusError, IOError {
        // The spec requires ignoring requests for a track that is no longer playing.
        if (player.has_track && (string) track_id == track_path ()) {
            player.seek (position / 1000000.0);
        }
    }

    public void open_uri (string uri) throws DBusError, IOError {
    }

    private void on_player_notify (Object object, ParamSpec pspec) {
        switch (pspec.name) {
            case "title":
                track_number++;
                queue ("Metadata");
                break;
            case "artist":
            case "album":
            case "artwork-url":
            case "duration":
                queue ("Metadata");
                break;
            case "playing":
            case "loading":
                queue ("PlaybackStatus");
                break;
            case "has-track":
                foreach (unowned string name in new string[] {
                    "PlaybackStatus", "Metadata", "CanGoNext", "CanGoPrevious", "CanPlay", "CanPause", "CanSeek"
                }) {
                    queue (name);
                }
                break;
        }
    }

    // Several properties change together when a track starts; they are sent in one signal.
    private void queue (string name) {
        pending[name] = true;
        if (flush_id == 0) {
            flush_id = Idle.add (flush);
        }
    }

    private bool flush () {
        flush_id = 0;

        var changed = new VariantBuilder (new VariantType ("a{sv}"));
        foreach (unowned string name in pending.get_keys ()) {
            changed.add_value (new Variant.dict_entry (new Variant.string (name), new Variant.variant (property_value (name))));
        }
        pending.remove_all ();

        try {
            connection.emit_signal (
                null, Mpris.OBJECT_PATH, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                new Variant.tuple ({
                    new Variant.string (INTERFACE_NAME),
                    changed.end (),
                    new Variant.strv ({})
                })
            );
        } catch (Error e) {
            warning ("Could not emit MPRIS PropertiesChanged: %s", e.message);
        }

        return false;
    }

    private Variant property_value (string name) {
        switch (name) {
            case "PlaybackStatus":
                return new Variant.string (playback_status);
            case "Metadata":
                var builder = new VariantBuilder (new VariantType ("a{sv}"));
                var table = metadata;
                foreach (unowned string key in table.get_keys ()) {
                    builder.add_value (new Variant.dict_entry (new Variant.string (key), new Variant.variant (table[key])));
                }
                return builder.end ();
            default:
                return new Variant.boolean (player.has_track);
        }
    }

    private string track_path () {
        return TRACK_PATH_PREFIX + track_number.to_string ();
    }

    private static int64 to_usec (double seconds) {
        return (int64) (seconds * 1000000.0);
    }
}
