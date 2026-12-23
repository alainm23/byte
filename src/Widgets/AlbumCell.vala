/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.AlbumCell : Gtk.Box {
    public const int ARTWORK_SIZE = 148;

    private Artwork artwork;
    private Gtk.Label title_label;
    private Gtk.Label artist_label;

    construct {
        orientation = Gtk.Orientation.VERTICAL;
        spacing = 2;
        halign = Gtk.Align.CENTER;
        add_css_class ("album-cell");

        artwork = new Artwork (ARTWORK_SIZE) {
            margin_bottom = 4
        };

        // max_width_chars = 1 with a width request keeps long titles from widening the cell.
        title_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END,
            max_width_chars = 1,
            width_request = ARTWORK_SIZE
        };
        title_label.add_css_class ("caption-heading");

        artist_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END,
            max_width_chars = 1,
            width_request = ARTWORK_SIZE
        };
        artist_label.add_css_class ("dimmed");
        artist_label.add_css_class ("caption");

        append (artwork);
        append (title_label);
        append (artist_label);
    }

    public void bind (Objects.Album album) {
        artwork.load (album.artwork_url);
        title_label.label = album.title;
        artist_label.label = album.artist;
    }
}
