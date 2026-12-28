/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.MediaRow : Adw.ActionRow {
    public Objects.MediaItem item { get; construct; }

    public MediaRow (Objects.MediaItem item) {
        Object (item: item);
    }

    construct {
        activatable = true;
        title = Markup.escape_text (item.title);
        title_lines = 1;
        subtitle_lines = 1;

        string kind = kind_label (item.kind);
        subtitle = Markup.escape_text (item.subtitle != "" ? "%s · %s".printf (kind, item.subtitle) : kind);

        var artwork = new Artwork (40) {
            margin_top = 6,
            margin_bottom = 6
        };
        artwork.load (item.artwork_url);
        add_prefix (artwork);

        if (item.kind == "album" || item.kind == "playlist") {
            add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
        }

        activated.connect (() => {
            if (item.kind == "album") {
                activate_action_variant ("win.show-remote-album", item.to_album_variant ());
            } else if (item.kind == "playlist") {
                activate_action_variant ("win.show-remote-playlist", item.to_playlist_variant ());
            } else {
                Services.Player.get_default ().play_item (item);
            }
        });
    }

    private static string kind_label (string kind) {
        switch (kind) {
            case "album":
                return _("Album");
            case "playlist":
                return _("Playlist");
            default:
                return _("Station");
        }
    }
}
