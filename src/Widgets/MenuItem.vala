/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.MenuItem : Gtk.Button {
    public string title { get; construct; }
    public string? icon_name { get; construct; default = null; }
    public bool arrow { get; set; default = false; }
    public bool destructive { get; set; default = false; }
    public bool autohide { get; set; default = true; }

    public signal void activate_item ();

    public MenuItem (string title, string? icon_name = null) {
        Object (title: title, icon_name: icon_name);
    }

    construct {
        hexpand = true;
        add_css_class ("flat");
        add_css_class ("menu-item");

        var content_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);

        if (icon_name != null) {
            content_box.append (new Gtk.Image.from_icon_name (icon_name));
        }

        content_box.append (new Gtk.Label (title) {
            xalign = 0,
            hexpand = true,
            ellipsize = Pango.EllipsizeMode.END,
            max_width_chars = 1
        });

        var arrow_image = new Gtk.Image.from_icon_name ("go-next-symbolic");
        bind_property ("arrow", arrow_image, "visible", BindingFlags.SYNC_CREATE);
        content_box.append (arrow_image);

        child = content_box;

        notify["destructive"].connect (update_destructive);
        update_destructive ();

        clicked.connect (() => {
            if (autohide) {
                var popover = (Gtk.Popover?) get_ancestor (typeof (Gtk.Popover));
                if (popover != null) {
                    popover.popdown ();
                }
            }

            activate_item ();
        });
    }

    private void update_destructive () {
        if (destructive) {
            add_css_class ("menu-item-danger");
        } else {
            remove_css_class ("menu-item-danger");
        }
    }
}
