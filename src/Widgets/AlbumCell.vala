/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.AlbumCell : Gtk.Box {
    private const int LOAD_SIZE = 256;

    public int size { get; construct; default = 148; }

    private Artwork artwork;
    private Gtk.Label title_label;
    private Gtk.Label artist_label;

    public AlbumCell (int size = 148) {
        Object (size: size);
    }

    construct {
        orientation = Gtk.Orientation.VERTICAL;
        spacing = 2;
        halign = Gtk.Align.START;
        add_css_class ("album-cell");

        artwork = new Artwork (size) {
            load_size = LOAD_SIZE,
            shrinkable = true,
            margin_bottom = 4
        };

        title_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END,
            max_width_chars = 1
        };
        title_label.add_css_class ("caption-heading");

        artist_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END,
            max_width_chars = 1
        };
        artist_label.add_css_class ("dimmed");
        artist_label.add_css_class ("caption");

        append (artwork);
        append (title_label);
        append (artist_label);
    }

    public void set_artwork_size (int artwork_size) {
        artwork.size = artwork_size;
    }

    public void bind (Objects.Album album) {
        set_content (album.title, album.artist, album.artwork_url);
    }

    public void set_content (string title, string subtitle, string? artwork_url) {
        artwork.load (artwork_url);
        title_label.label = title;
        artist_label.label = subtitle;
    }
}
