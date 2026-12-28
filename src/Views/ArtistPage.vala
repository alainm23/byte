/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.ArtistPage : Adw.NavigationPage {
    public Objects.Artist artist { get; construct; }

    private Services.Player player;
    private GLib.ListStore songs;
    private Widgets.Shelf albums_shelf;
    private Widgets.Shelf songs_shelf;
    private Gtk.Box actions_row;
    private Gtk.Stack content_stack;

    public ArtistPage (Objects.Artist artist) {
        Object (artist: artist, title: artist.name);
    }

    construct {
        player = Services.Player.get_default ();
        songs = new GLib.ListStore (typeof (Objects.Song));

        var avatar = new Adw.Avatar (88, artist.name, true) {
            halign = Gtk.Align.CENTER
        };
        Services.ArtworkCache.get_default ().load_avatar (avatar, artist.artwork_url);

        var name_label = new Gtk.Label (artist.name) {
            wrap = true,
            justify = Gtk.Justification.CENTER
        };
        name_label.add_css_class ("title-2");

        var summary_label = new Gtk.Label (artist.summary);
        summary_label.add_css_class ("dimmed");

        var play_button = new Widgets.PillButton ("media-playback-start-symbolic", _("Play"));
        play_button.add_css_class ("suggested-action");
        play_button.clicked.connect (() => player.play_all (songs, false));

        var shuffle_button = new Widgets.PillButton ("media-playlist-shuffle-symbolic", _("Shuffle"));
        shuffle_button.clicked.connect (() => player.play_all (songs, true));

        actions_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            homogeneous = true,
            halign = Gtk.Align.CENTER,
            margin_top = 6
        };
        actions_row.append (play_button);
        actions_row.append (shuffle_button);

        var header = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) {
            margin_start = 12,
            margin_end = 12
        };
        header.append (avatar);
        header.append (name_label);
        header.append (summary_label);
        header.append (actions_row);

        albums_shelf = new Widgets.Shelf (_("Albums"));

        songs_shelf = new Widgets.Shelf (artist.remote_id != null ? _("Top Songs") : _("Songs"));
        songs_shelf.row_activated.connect ((index) => player.play_from (songs, index));

        var shelves_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
        shelves_box.append (albums_shelf);
        shelves_box.append (songs_shelf);

        var message_label = new Gtk.Label (_("Could not load the artist")) {
            margin_top = 12
        };
        message_label.add_css_class ("dimmed");

        content_stack = new Gtk.Stack ();
        content_stack.add_named (new Adw.Spinner () {
            width_request = 32,
            height_request = 32,
            halign = Gtk.Align.CENTER,
            margin_top = 12
        }, "loading");
        content_stack.add_named (message_label, "error");
        content_stack.add_named (shelves_box, "content");

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_top = 12,
            margin_bottom = 64
        };
        box.append (header);
        box.append (content_stack);

        var toolbar_view = new Adw.ToolbarView () {
            content = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                child = box
            }
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar () {
            title_widget = new Widgets.HeaderTitle (artist.name)
        });

        child = toolbar_view;

        if (artist.remote_id == null) {
            load_library ();
        } else {
            actions_row.sensitive = false;
            load_remote.begin ();
        }
    }

    private void load_library () {
        var database = Services.Database.get_default ();

        var album_rows = new GenericArray<Gtk.Widget> ();
        foreach (var album in database.get_artist_albums (artist.name)) {
            album_rows.add (new Widgets.AlbumRow (album));
        }
        albums_shelf.set_rows (album_rows);

        fill_songs (database.get_artist_songs (artist.name));
        content_stack.visible_child_name = "content";
    }

    private async void load_remote () {
        Json.Object catalog;
        try {
            catalog = yield Byte.Engine.get_default ().fetch_artist_catalog (artist.remote_id);
        } catch (Error e) {
            warning ("Loading artist %s failed: %s", artist.name, e.message);
            content_stack.visible_child_name = "error";
            return;
        }

        var album_rows = new GenericArray<Gtk.Widget> ();
        foreach (var element in objects (catalog, "albums")) {
            var item = Objects.MediaItem.from_json (element);
            if (item != null) {
                album_rows.add (new Widgets.MediaRow (item));
            }
        }
        albums_shelf.set_rows (album_rows);

        var result = new GenericArray<Objects.Song> ();
        int position = 0;
        foreach (var element in objects (catalog, "songs")) {
            var song = Objects.Song.from_json (element, position++);
            if (song != null) {
                result.add (song);
            }
        }
        fill_songs (result);

        actions_row.sensitive = result.length > 0;
        content_stack.visible_child_name = "content";
    }

    private void fill_songs (GenericArray<Objects.Song> artist_songs) {
        var song_rows = new GenericArray<Gtk.Widget> ();
        foreach (var song in artist_songs) {
            songs.append (song);

            var row = new Widgets.SongRow () {
                go_to_artist = false
            };
            row.bind (song);
            song_rows.add (row);
        }

        songs_shelf.set_rows (song_rows);
    }

    private static GenericArray<Json.Object> objects (Json.Object json, string member) {
        var result = new GenericArray<Json.Object> ();
        if (!json.has_member (member) || json.get_member (member).get_node_type () != Json.NodeType.ARRAY) {
            return result;
        }

        foreach (var element in json.get_array_member (member).get_elements ()) {
            if (element.get_node_type () == Json.NodeType.OBJECT) {
                result.add (element.get_object ());
            }
        }

        return result;
    }
}
