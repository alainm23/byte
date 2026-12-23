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
        // Titles come from Apple and may contain "&" or "<", which markup would reject.
        use_markup = false;
        activatable = true;
        title = item.title;
        title_lines = 1;
        subtitle_lines = 1;

        string kind = kind_label (item.kind);
        subtitle = item.subtitle != "" ? "%s · %s".printf (kind, item.subtitle) : kind;

        var artwork = new Artwork (40) {
            margin_top = 6,
            margin_bottom = 6
        };
        artwork.load (item.artwork_url);
        add_prefix (artwork);

        activated.connect (() => Services.Player.get_default ().play_item (item));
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
