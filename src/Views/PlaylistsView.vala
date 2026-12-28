/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.PlaylistsView : Adw.Bin {
    private Gtk.ListBox list_box;
    private Gtk.Stack stack;

    construct {
        list_box = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE,
            margin_start = 12,
            margin_end = 12,
            margin_top = 12,
            margin_bottom = 64,
            valign = Gtk.Align.START
        };
        list_box.add_css_class ("boxed-list");

        var empty_page = new Adw.StatusPage () {
            icon_name = "view-list-bullet-symbolic",
            title = _("No Playlists Yet"),
            description = _("Your Apple Music playlists will appear here.")
        };
        empty_page.add_css_class ("compact");

        stack = new Gtk.Stack ();
        stack.add_named (empty_page, "empty");
        stack.add_named (new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = list_box
        }, "list");

        child = stack;

        Services.Database.get_default ().playlists_changed.connect (reload);
        reload ();
    }

    private void reload () {
        list_box.remove_all ();

        var playlists = Services.Database.get_default ().get_playlists ();
        foreach (var playlist in playlists) {
            list_box.append (build_row (playlist));
        }

        stack.visible_child_name = playlists.length > 0 ? "list" : "empty";
    }

    private Adw.ActionRow build_row (Objects.Playlist playlist) {
        var artwork = new Widgets.Artwork (40) {
            margin_top = 6,
            margin_bottom = 6
        };
        artwork.load (playlist.artwork_url);

        var row = new Adw.ActionRow () {
            title = Markup.escape_text (playlist.name),
            title_lines = 1,
            activatable = true
        };
        row.add_prefix (artwork);
        row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
        row.activated.connect (() => {
            activate_action_variant ("win.show-playlist", new Variant.string (playlist.id));
        });

        return row;
    }
}
