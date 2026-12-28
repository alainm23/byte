/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.AlbumPage : Adw.NavigationPage {
    private const int ARTWORK_SIZE = 160;

    public Objects.Album album { get; construct; }
    public string? remote_id { get; construct; default = null; }

    private Services.Player player;
    private GLib.ListStore songs;
    private bool multiple_discs = false;
    private Gtk.Label summary_label;
    private Gtk.ListBox tracks;
    private Gtk.Stack tracks_stack;
    private Gtk.Box actions_row;

    public AlbumPage (Objects.Album album) {
        Object (album: album, title: album.title);
    }

    public AlbumPage.remote (Objects.Album album, string remote_id) {
        Object (album: album, title: album.title, remote_id: remote_id);
    }

    construct {
        player = Services.Player.get_default ();
        songs = new GLib.ListStore (typeof (Objects.Song));

        var artwork = new Widgets.Artwork (ARTWORK_SIZE);
        artwork.add_css_class ("large");
        artwork.load (album.artwork_url);

        var title_label = new Gtk.Label (album.title) {
            wrap = true,
            justify = Gtk.Justification.CENTER,
            margin_top = 8
        };
        title_label.add_css_class ("title-2");

        var artist_button = new Gtk.Button.with_label (album.artist) {
            halign = Gtk.Align.CENTER
        };
        artist_button.add_css_class ("flat");
        artist_button.add_css_class ("accent");
        artist_button.add_css_class ("artist-link");
        artist_button.clicked.connect (() => {
            activate_action_variant ("win.show-artist", new Variant.string (album.artist));
        });
        artist_button.sensitive = Services.Database.get_default ().get_artist (album.artist) != null;

        summary_label = new Gtk.Label (null);
        summary_label.add_css_class ("dimmed");
        summary_label.add_css_class ("caption");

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
        header.append (artwork);
        header.append (title_label);
        header.append (artist_button);
        header.append (summary_label);
        header.append (actions_row);

        tracks = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE,
            margin_start = 12,
            margin_end = 12
        };
        tracks.add_css_class ("boxed-list");
        tracks.row_activated.connect ((row) => player.play_from (songs, row.get_index ()));

        var message_label = new Gtk.Label (_("Could not load the songs")) {
            margin_top = 12
        };
        message_label.add_css_class ("dimmed");

        tracks_stack = new Gtk.Stack ();
        tracks_stack.add_named (new Adw.Spinner () {
            width_request = 32,
            height_request = 32,
            halign = Gtk.Align.CENTER,
            margin_top = 12
        }, "loading");
        tracks_stack.add_named (message_label, "error");
        tracks_stack.add_named (tracks, "tracks");

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_top = 12,
            margin_bottom = 64
        };
        box.append (header);
        box.append (tracks_stack);

        var toolbar_view = new Adw.ToolbarView () {
            content = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                child = box
            }
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar () {
            title_widget = new Widgets.HeaderTitle (album.title)
        });

        child = toolbar_view;

        if (remote_id == null) {
            summary_label.label = album.summary;
            fill_tracks (Services.Database.get_default ().get_album_songs (album.artist, album.title));
        } else {
            actions_row.sensitive = false;
            load_remote_tracks.begin ();
        }
    }

    private async void load_remote_tracks () {
        Json.Array items;
        try {
            items = yield Byte.Engine.get_default ().fetch_album_tracks (remote_id);
        } catch (Error e) {
            warning ("Loading album %s failed: %s", album.title, e.message);
            tracks_stack.visible_child_name = "error";
            return;
        }

        var result = new GenericArray<Objects.Song> ();
        int position = 0;
        foreach (var element in items.get_elements ()) {
            if (element.get_node_type () != Json.NodeType.OBJECT) {
                continue;
            }

            var song = Objects.Song.from_json (element.get_object (), position++);
            if (song != null) {
                result.add (song);
            }
        }

        album.song_count = result.length;
        int64 duration = 0;
        foreach (var song in result) {
            duration += song.duration_ms;
            album.release_date = album.release_date ?? song.release_date;
        }
        album.duration_ms = duration;

        summary_label.label = album.summary;
        actions_row.sensitive = result.length > 0;
        fill_tracks (result);
    }

    private void fill_tracks (GenericArray<Objects.Song> album_songs) {
        int first_disc = -1;
        foreach (var song in album_songs) {
            if (first_disc == -1) {
                first_disc = song.disc_number;
            } else if (song.disc_number != first_disc) {
                multiple_discs = true;
            }

            songs.append (song);

            var row = new Widgets.SongRow (true) {
                go_to_album = false
            };
            row.bind (song);
            tracks.append (row);
        }

        if (multiple_discs) {
            tracks.set_header_func (update_disc_header);
        }

        tracks_stack.visible_child_name = "tracks";
    }

    private void update_disc_header (Gtk.ListBoxRow row, Gtk.ListBoxRow? before) {
        var song = (Objects.Song) songs.get_item (row.get_index ());
        if (before != null && ((Objects.Song) songs.get_item (before.get_index ())).disc_number == song.disc_number) {
            row.set_header (null);
            return;
        }

        var label = new Gtk.Label (_("Disc %d").printf (song.disc_number)) {
            xalign = 0,
            margin_start = 12,
            margin_top = 12,
            margin_bottom = 6
        };
        label.add_css_class ("heading");
        label.add_css_class ("dimmed");

        row.set_header (label);
    }
}
