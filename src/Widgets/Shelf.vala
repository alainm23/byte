/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.Shelf : Gtk.Box {
    private const int COLLAPSED_ROWS = 4;

    public string title { get; construct; }

    public signal void row_activated (int index);

    private Gtk.ListBox list_box;
    private Gtk.Button expand_button;
    private bool expanded = false;

    public Shelf (string title) {
        Object (title: title);
    }

    construct {
        orientation = Gtk.Orientation.VERTICAL;
        spacing = 6;
        margin_start = 12;
        margin_end = 12;

        var title_label = new Gtk.Label (title) {
            xalign = 0,
            hexpand = true,
            margin_start = 6
        };
        title_label.add_css_class ("heading");

        expand_button = new Gtk.Button () {
            valign = Gtk.Align.CENTER
        };
        expand_button.add_css_class ("flat");
        expand_button.add_css_class ("caption-heading");
        expand_button.add_css_class ("accent");
        expand_button.clicked.connect (() => {
            expanded = !expanded;
            update_rows ();
        });

        var header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        header.append (title_label);
        header.append (expand_button);

        list_box = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE
        };
        list_box.add_css_class ("boxed-list");
        list_box.row_activated.connect ((row) => row_activated (row.get_index ()));

        append (header);
        append (list_box);

        visible = false;
    }

    public void set_rows (GenericArray<Gtk.Widget> rows) {
        list_box.remove_all ();
        foreach (var row in rows) {
            list_box.append (row);
        }

        expanded = false;
        visible = rows.length > 0;
        update_rows ();
    }

    private void update_rows () {
        int index = 0;
        for (var row = list_box.get_first_child (); row != null; row = row.get_next_sibling ()) {
            row.visible = expanded || index < COLLAPSED_ROWS;
            index++;
        }

        expand_button.visible = index > COLLAPSED_ROWS;
        expand_button.label = expanded ? _("Show Less") : _("Show All");
    }
}
