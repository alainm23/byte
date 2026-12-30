/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.CollectionBar : Adw.Bin {
    public string count_text {
        get { return count_label.label; }
        set { count_label.label = value; }
    }

    public Gtk.SearchEntry entry { get; private set; }

    private Gtk.Label count_label;
    private Gtk.Box actions;
    private Gtk.Stack stack;

    construct {
        count_label = new Gtk.Label (null) {
            xalign = 0,
            hexpand = true,
            ellipsize = Pango.EllipsizeMode.END
        };
        count_label.add_css_class ("overline");
        count_label.add_css_class ("dimmed");
        count_label.add_css_class ("monospace");

        var search_button = new Gtk.Button.from_icon_name ("system-search-symbolic") {
            tooltip_text = _("Search"),
            valign = Gtk.Align.CENTER
        };
        search_button.add_css_class ("flat");
        search_button.add_css_class ("circular");

        actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        actions.append (count_label);
        actions.append (search_button);

        entry = new Gtk.SearchEntry () {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };

        var close_button = new Gtk.Button.from_icon_name ("window-close-symbolic") {
            tooltip_text = _("Close Search"),
            valign = Gtk.Align.CENTER
        };
        close_button.add_css_class ("flat");
        close_button.add_css_class ("circular");

        var search_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        search_box.append (entry);
        search_box.append (close_button);

        stack = new Gtk.Stack () {
            vhomogeneous = true,
            margin_start = 12,
            margin_end = 12,
            margin_top = 6,
            margin_bottom = 6
        };
        stack.add_named (actions, "actions");
        stack.add_named (search_box, "search");

        child = stack;

        search_button.clicked.connect (open_search);
        close_button.clicked.connect (close_search);
        entry.stop_search.connect (close_search);
    }

    public void add_action (Gtk.Widget widget) {
        actions.append (widget);
    }

    public void prepend_action (Gtk.Widget widget) {
        actions.insert_child_after (widget, count_label);
    }

    public void open_search () {
        stack.visible_child_name = "search";
        entry.grab_focus ();
    }

    public void close_search () {
        entry.text = "";
        stack.visible_child_name = "actions";
    }
}
