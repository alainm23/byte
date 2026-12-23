/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.ArtistPage : Adw.NavigationPage {
    public Objects.Artist artist { get; construct; }

    private GLib.ListStore songs;

    public ArtistPage (Objects.Artist artist) {
        Object (artist: artist, title: artist.name);
    }

    construct {
        var database = Services.Database.get_default ();
        var player = Services.Player.get_default ();

        songs = new GLib.ListStore (typeof (Objects.Song));
        foreach (var song in database.get_artist_songs (artist.name)) {
            songs.append (song);
        }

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

        var actions_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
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

        var album_rows = new GenericArray<Gtk.Widget> ();
        foreach (var album in database.get_artist_albums (artist.name)) {
            album_rows.add (new Widgets.AlbumRow (album));
        }

        var albums_shelf = new Widgets.Shelf (_("Albums"));
        albums_shelf.set_rows (album_rows);

        var song_rows = new GenericArray<Gtk.Widget> ();
        for (uint i = 0; i < songs.get_n_items (); i++) {
            var row = new Widgets.SongRow ();
            row.bind ((Objects.Song) songs.get_item (i));
            song_rows.add (row);
        }

        var songs_shelf = new Widgets.Shelf (_("Songs"));
        songs_shelf.set_rows (song_rows);
        songs_shelf.row_activated.connect ((index) => player.play_from (songs, index));

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_top = 12,
            margin_bottom = 64
        };
        box.append (header);
        box.append (albums_shelf);
        box.append (songs_shelf);

        var toolbar_view = new Adw.ToolbarView () {
            content = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                child = box
            }
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar ());

        child = toolbar_view;
    }
}
