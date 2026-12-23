/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.HomeView : Adw.Bin {
    private const string[] KEYS = {
        Services.HomeFeed.RECENTLY_PLAYED,
        Services.HomeFeed.RECOMMENDATIONS,
        Services.HomeFeed.HEAVY_ROTATION,
        Services.HomeFeed.RECENTLY_ADDED
    };

    private Gtk.Stack stack;
    private Widgets.Shelf[] shelves = {};

    construct {
        shelves = {
            new Widgets.Shelf (_("Recently Played")),
            new Widgets.Shelf (_("Made for You")),
            new Widgets.Shelf (_("Heavy Rotation")),
            new Widgets.Shelf (_("Recently Added"))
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
        stack.add_named (empty_page, "empty");
        stack.add_named (scrolled_window, "shelves");

        child = stack;

        Services.HomeFeed.get_default ().changed.connect (reload);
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

        stack.visible_child_name = any ? "shelves" : "empty";
    }
}
