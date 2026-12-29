/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.PlaylistView : Adw.NavigationPage {
    private const int ARTWORK_SIZE = 144;
    private const int DESCRIPTION_LINES = 2;

    public Objects.Playlist playlist { get; construct; }
    public bool is_remote { get; construct; default = false; }

    private GLib.ListStore songs;
    private Gtk.ListBox tracks;
    private Gtk.Stack tracks_stack;
    private Gtk.Label summary_label;
    private bool refreshing = false;

    public PlaylistView (Objects.Playlist playlist) {
        Object (playlist: playlist);
    }

    public PlaylistView.remote (Objects.Playlist playlist) {
        Object (playlist: playlist, is_remote: true);
    }

    construct {
        title = playlist.name;
        var player = Services.Player.get_default ();
        songs = new GLib.ListStore (typeof (Objects.Song));

        var artwork = new Widgets.Artwork (ARTWORK_SIZE);
        artwork.add_css_class ("large");
        artwork.add_css_class ("cover");
        artwork.load (playlist.artwork_url);

        var kind_label = new Gtk.Label (_("Playlist").up ()) {
            margin_top = 12
        };
        kind_label.add_css_class ("overline");
        kind_label.add_css_class ("dimmed");

        var name_label = new Gtk.Label (playlist.name) {
            wrap = true,
            justify = Gtk.Justification.CENTER
        };
        name_label.add_css_class ("title-1");

        summary_label = new Gtk.Label (null);
        summary_label.add_css_class ("dimmed");
        summary_label.add_css_class ("caption");

        var play_button = new Widgets.PillButton ("media-playback-start-symbolic", _("Play"));
        play_button.add_css_class ("suggested-action");
        play_button.clicked.connect (() => player.play_all (songs, false, playlist));

        var shuffle_button = new Widgets.PillButton ("media-playlist-shuffle-symbolic", _("Shuffle"));
        shuffle_button.clicked.connect (() => player.play_all (songs, true, playlist));

        var actions_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            homogeneous = true,
            halign = Gtk.Align.CENTER,
            margin_top = 8
        };
        actions_row.append (play_button);
        actions_row.append (shuffle_button);

        var header = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) {
            margin_start = 12,
            margin_end = 12
        };
        header.append (artwork);
        header.append (kind_label);
        header.append (name_label);
        header.append (summary_label);
        header.append (actions_row);

        string description = playlist.description ?? "";
        if (description != "") {
            var description_label = new Gtk.Label (description) {
                wrap = true,
                lines = DESCRIPTION_LINES,
                ellipsize = Pango.EllipsizeMode.END,
                justify = Gtk.Justification.CENTER,
                margin_top = 8
            };
            description_label.add_css_class ("dimmed");

            var expand_gesture = new Gtk.GestureClick ();
            expand_gesture.released.connect (() => {
                description_label.lines = description_label.lines == DESCRIPTION_LINES ? -1 : DESCRIPTION_LINES;
            });
            description_label.add_controller (expand_gesture);

            header.append (description_label);
        }

        tracks = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE,
            margin_start = 12,
            margin_end = 12
        };
        tracks.add_css_class ("boxed-list");
        tracks.row_activated.connect ((row) => player.play_from (songs, row.get_index (), playlist));

        var empty_page = new Adw.StatusPage () {
            icon_name = "audio-x-generic-symbolic",
            title = _("No Songs"),
            description = _("This playlist is empty.")
        };
        empty_page.add_css_class ("compact");

        tracks_stack = new Gtk.Stack () {
            vhomogeneous = false
        };
        tracks_stack.add_named (new Adw.Spinner () {
            width_request = 32,
            height_request = 32,
            margin_top = 24
        }, "loading");
        tracks_stack.add_named (empty_page, "empty");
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
            title_widget = new Widgets.HeaderTitle (playlist.name)
        });

        child = toolbar_view;

        refreshing = true;

        if (is_remote) {
            show_songs (new GenericArray<Objects.Song> ());
            refresh.begin ();
            return;
        }

        Services.Database.get_default ().playlist_tracks_changed.connect ((playlist_id) => {
            if (playlist_id == playlist.id) {
                reload ();
            }
        });

        reload ();
        refresh.begin ();
    }

    private void reload () {
        show_songs (Services.Database.get_default ().get_playlist_songs (playlist.id));
    }

    private void show_songs (GenericArray<Objects.Song> list) {
        songs.remove_all ();
        tracks.remove_all ();

        int64 duration_ms = 0;
        foreach (var song in list) {
            songs.append (song);
            duration_ms += song.duration_ms;

            var row = new Widgets.SongRow () {
                playlist = !is_remote && playlist.can_edit ? playlist : null
            };
            row.bind (song);
            tracks.append (row);
        }

        summary_label.label = summary (list.length, duration_ms);
        summary_label.visible = list.length > 0;

        if (list.length > 0) {
            tracks_stack.visible_child_name = "tracks";
        } else {
            tracks_stack.visible_child_name = refreshing ? "loading" : "empty";
        }
    }

    private async void refresh () {
        try {
            var items = yield Byte.Engine.get_default ().fetch_playlist_tracks (playlist.id);

            var list = new GenericArray<Objects.Song> ();
            int position = 0;
            foreach (var element in items.get_elements ()) {
                if (element.get_node_type () != Json.NodeType.OBJECT) {
                    continue;
                }

                var song = Objects.Song.from_json (element.get_object (), position);
                if (song != null) {
                    list.add (song);
                    position++;
                }
            }

            refreshing = false;
            if (is_remote) {
                show_songs (list);
            } else {
                Services.Database.get_default ().replace_playlist_tracks (playlist.id, list);
            }
        } catch (Error e) {
            warning ("Could not load playlist %s: %s", playlist.id, e.message);
            refreshing = false;
            if (is_remote) {
                show_songs (new GenericArray<Objects.Song> ());
            } else {
                reload ();
            }
        }
    }

    private static string summary (int count, int64 duration_ms) {
        int minutes = (int) ((duration_ms + 30000) / 60000);
        string time = minutes >= 60
            ? _("%d h %d min").printf (minutes / 60, minutes % 60)
            : ngettext ("%d min", "%d min", minutes).printf (minutes);

        return "%s · %s".printf (ngettext ("%d song", "%d songs", count).printf (count), time);
    }
}
