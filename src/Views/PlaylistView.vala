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
    private Gtk.Label name_label;
    private Gtk.Label description_label;
    private Widgets.HeaderTitle header_title;
    private Widgets.PlaylistMenu? playlist_menu = null;
    private ulong playlists_handler = 0;
    private ulong[] settings_handlers = {};
    private GenericArray<Objects.Song> loaded = new GenericArray<Objects.Song> ();
    private string sort_by = "playlist-order";
    private bool descending = false;
    private ulong tracks_handler = 0;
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

        name_label = new Gtk.Label (playlist.name) {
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
            homogeneous = true
        };
        actions_row.append (play_button);
        actions_row.append (shuffle_button);

        playlist_menu = new Widgets.PlaylistMenu (true) {
            playlist = playlist
        };
        playlist_menu.attach (this);

        var menu_button = new Gtk.MenuButton () {
            icon_name = "view-more-symbolic",
            tooltip_text = _("More"),
            valign = Gtk.Align.CENTER,
            popover = playlist_menu.popover
        };
        menu_button.add_css_class ("circular");

        var actions_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            halign = Gtk.Align.CENTER,
            margin_top = 8
        };
        actions_box.append (actions_row);
        actions_box.append (menu_button);

        var header = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) {
            margin_start = 12,
            margin_end = 12
        };
        header.append (artwork);
        header.append (kind_label);
        header.append (name_label);
        header.append (summary_label);
        header.append (actions_box);

        description_label = new Gtk.Label (null) {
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
        update_details (playlist);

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
        header_title = new Widgets.HeaderTitle (playlist.name);
        var header_bar = new Adw.HeaderBar () {
            title_widget = header_title
        };
        toolbar_view.add_top_bar (header_bar);


        settings_handlers += Byte.Application.settings.changed["playlist-songs-sort-by"].connect (update_sort);
        settings_handlers += Byte.Application.settings.changed["playlist-songs-sort-order"].connect (update_sort);
        read_sort ();

        child = toolbar_view;

        refreshing = true;

        if (is_remote) {
            show_songs (new GenericArray<Objects.Song> ());
            refresh.begin ();
            return;
        }

        var database = Services.Database.get_default ();
        tracks_handler = database.playlist_tracks_changed.connect ((playlist_id) => {
            if (playlist_id == playlist.id) {
                reload ();
            }
        });
        playlists_handler = database.playlists_changed.connect (on_playlists_changed);

        reload ();
        refresh.begin ();
    }

    private void on_playlists_changed () {
        var current = Services.Database.get_default ().get_playlist (playlist.id);
        if (current == null) {
            activate_action ("navigation.pop", null);
            return;
        }

        update_details (current);
        playlist_menu.playlist = current;
    }

    private void update_details (Objects.Playlist details) {
        title = details.name;
        name_label.label = details.name;
        if (header_title != null) {
            header_title.title = details.name;
        }

        string description = details.description ?? "";
        description_label.label = description;
        description_label.visible = description != "";
    }

    public override void dispose () {
        var database = Services.Database.get_default ();
        if (playlists_handler != 0) {
            database.disconnect (playlists_handler);
            playlists_handler = 0;
        }
        if (tracks_handler != 0) {
            database.disconnect (tracks_handler);
            tracks_handler = 0;
        }

        foreach (ulong handler in settings_handlers) {
            Byte.Application.settings.disconnect (handler);
        }
        settings_handlers = {};

        base.dispose ();
    }

    private void reload () {
        show_songs (Services.Database.get_default ().get_playlist_songs (playlist.id));
    }

    private void read_sort () {
        sort_by = Byte.Application.settings.get_string ("playlist-songs-sort-by");
        descending = Byte.Application.settings.get_string ("playlist-songs-sort-order") == "descending";
    }

    private void update_sort () {
        read_sort ();
        show_songs (loaded);
    }

    private int compare (Objects.Song a, Objects.Song b) {
        int result;
        switch (sort_by) {
            case "title":
                result = compare_text (a.title, b.title);
                break;
            case "artist":
                result = compare_text (a.artist, b.artist);
                break;
            case "album":
                result = compare_text (a.album, b.album);
                break;
            case "release-date":
            case "date-added":
                string? a_date = sort_by == "release-date" ? a.release_date : a.date_added;
                string? b_date = sort_by == "release-date" ? b.release_date : b.date_added;
                // Songs without a date stay at the end in both orders.
                if ((a_date == null) != (b_date == null)) {
                    return a_date == null ? 1 : -1;
                }
                result = strcmp (a_date ?? "", b_date ?? "");
                break;
            default:
                result = 0;
                break;
        }

        if (result == 0) {
            result = a.position - b.position;
        }

        return descending ? -result : result;
    }

    private static int compare_text (string? a, string? b) {
        return (a ?? "").casefold ().collate ((b ?? "").casefold ());
    }

    private void show_songs (GenericArray<Objects.Song> list) {
        loaded = list;
        songs.remove_all ();
        tracks.remove_all ();

        var sorted = new GenericArray<Objects.Song> ();
        foreach (var song in list) {
            sorted.add (song);
        }
        if (sort_by != "playlist-order" || descending) {
            sorted.sort_with_data ((a, b) => compare (a, b));
        }

        int64 duration_ms = 0;
        foreach (var song in sorted) {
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
