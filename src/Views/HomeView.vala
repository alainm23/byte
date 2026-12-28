/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.HomeView : Adw.Bin {
    private const string[] KEYS = {
        Services.HomeFeed.RECENTLY_PLAYED,
        Services.HomeFeed.RECOMMENDATIONS,
        Services.HomeFeed.HEAVY_ROTATION,
        Services.HomeFeed.RECENTLY_ADDED,
        Services.HomeFeed.TOP_ALBUMS,
        Services.HomeFeed.TOP_PLAYLISTS
    };

    private Gtk.Stack stack;
    private Widgets.Shelf[] shelves = {};

    construct {
        shelves = {
            new Widgets.Shelf (_("Recently Played")),
            new Widgets.Shelf (_("Made for You")),
            new Widgets.Shelf (_("Heavy Rotation")),
            new Widgets.Shelf (_("Recently Added")),
            new Widgets.Shelf (_("Top Albums")),
            new Widgets.Shelf (_("Top Playlists"))
        };

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_top = 12,
            margin_bottom = 64
        };
        foreach (var shelf in shelves) {
            box.append (shelf);
        }

        var scrolled_window = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = box
        };

        var empty_page = new Adw.StatusPage () {
            icon_name = "go-home-symbolic",
            title = _("Nothing Here Yet"),
            description = _("Your recently played music and recommendations will appear here.")
        };
        empty_page.add_css_class ("compact");

        stack = new Gtk.Stack ();
        stack.add_named (new Adw.Spinner () {
            width_request = 32,
            height_request = 32,
            halign = Gtk.Align.CENTER,
            valign = Gtk.Align.CENTER
        }, "loading");
        stack.add_named (empty_page, "empty");
        stack.add_named (scrolled_window, "shelves");

        child = stack;

        Services.HomeFeed.get_default ().changed.connect (reload);
        Services.HomeFeed.get_default ().notify["refreshing"].connect (reload);
        Byte.Engine.get_default ().notify["state"].connect (reload);
        reload ();
    }

    private void reload () {
        var feed = Services.HomeFeed.get_default ();
        bool any = false;

        for (int i = 0; i < shelves.length; i++) {
            var rows = new GenericArray<Gtk.Widget> ();
            foreach (var item in feed.get_shelf (KEYS[i])) {
                rows.add (new Widgets.MediaRow (item));
            }

            shelves[i].set_rows (rows);
            any = any || rows.length > 0;
        }

        if (any) {
            stack.visible_child_name = "shelves";
        } else {
            stack.visible_child_name = is_loading () ? "loading" : "empty";
        }
    }

    private static bool is_loading () {
        var state = Byte.Engine.get_default ().state;
        return Services.HomeFeed.get_default ().refreshing
            || state == Byte.EngineState.STARTING
            || state == Byte.EngineState.SIGNING_IN;
    }
}
