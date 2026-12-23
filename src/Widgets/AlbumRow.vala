/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.AlbumRow : Adw.ActionRow {
    public Objects.Album album { get; construct; }

    public AlbumRow (Objects.Album album) {
        Object (album: album);
    }

    construct {
        use_markup = false;
        activatable = true;
        title = album.title;
        title_lines = 1;
        subtitle = album.year != null ? "%s · %s".printf (album.year, album.songs_text) : album.songs_text;

        var artwork = new Artwork (40) {
            margin_top = 6,
            margin_bottom = 6
        };
        artwork.load (album.artwork_url);
        add_prefix (artwork);

        add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));

        activated.connect (() => {
            activate_action_variant ("win.show-album", new Variant ("(ss)", album.artist, album.title));
        });
    }
}
