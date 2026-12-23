/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.AlbumPage : Adw.NavigationPage {
    private const int ARTWORK_SIZE = 160;

    public Objects.Album album { get; construct; }

    private GLib.ListStore songs;
    private bool multiple_discs = false;

    public AlbumPage (Objects.Album album) {
        Object (album: album, title: album.title);
    }

    construct {
        var player = Services.Player.get_default ();

        songs = new GLib.ListStore (typeof (Objects.Song));
        int first_disc = -1;
        foreach (var song in Services.Database.get_default ().get_album_songs (album.artist, album.title)) {
            if (first_disc == -1) {
                first_disc = song.disc_number;
            } else if (song.disc_number != first_disc) {
                multiple_discs = true;
            }

            songs.append (song);
        }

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

        var summary_label = new Gtk.Label (album.summary);
        summary_label.add_css_class ("dimmed");
        summary_label.add_css_class ("caption");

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
        header.append (artwork);
        header.append (title_label);
        header.append (artist_button);
        header.append (summary_label);
        header.append (actions_row);

        var tracks = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE,
            margin_start = 12,
            margin_end = 12
        };
        tracks.add_css_class ("boxed-list");
        for (uint i = 0; i < songs.get_n_items (); i++) {
            var row = new Widgets.SongRow (true);
            row.bind ((Objects.Song) songs.get_item (i));
            tracks.append (row);
        }

        if (multiple_discs) {
            tracks.set_header_func (update_disc_header);
        }

        tracks.row_activated.connect ((row) => player.play_from (songs, row.get_index ()));

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_top = 12,
            margin_bottom = 64
        };
        box.append (header);
        box.append (tracks);

        var toolbar_view = new Adw.ToolbarView () {
            content = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                child = box
            }
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar ());

        child = toolbar_view;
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
