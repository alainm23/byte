/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

// A popover menu row that expands into a list of radio options, after Planify's MenuPicker.
public class Byte.Widgets.MenuPicker : Adw.Bin {
    public string title { get; construct; }
    public string? icon_name { get; construct; default = null; }

    private string _selected = "";
    public string selected {
        get {
            return _selected;
        }

        set {
            if (value == _selected) {
                return;
            }

            _selected = value;
            update_selected ();
        }
    }

    private Gtk.Label value_label;
    private Gtk.Image arrow_icon;
    private Gtk.ListBox list_box;
    private Gtk.Revealer list_revealer;
    private Gtk.CheckButton group = new Gtk.CheckButton ();
    private HashTable<string, Gtk.CheckButton> options =
        new HashTable<string, Gtk.CheckButton> (str_hash, str_equal);
    private HashTable<string, string> titles = new HashTable<string, string> (str_hash, str_equal);

    public MenuPicker (string title, string? icon_name = null) {
        Object (title: title, icon_name: icon_name);
    }

    construct {
        hexpand = true;

        var content_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);

        if (icon_name != null) {
            content_box.append (new Gtk.Image.from_icon_name (icon_name));
        }

        content_box.append (new Gtk.Label (title) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END,
            max_width_chars = 1,
            hexpand = true
        });

        value_label = new Gtk.Label (null) {
            ellipsize = Pango.EllipsizeMode.END,
            max_width_chars = 12
        };
        value_label.add_css_class ("dimmed");
        value_label.add_css_class ("caption");
        content_box.append (value_label);

        arrow_icon = new Gtk.Image.from_icon_name ("go-next-symbolic");
        content_box.append (arrow_icon);

        var button = new Gtk.Button () {
            child = content_box
        };
        button.add_css_class ("flat");
        button.add_css_class ("menu-item");

        list_box = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE
        };
        list_box.add_css_class ("menu-picker-list");
        list_box.row_activated.connect ((row) => {
            ((Gtk.CheckButton) row.child).active = true;
        });

        list_revealer = new Gtk.Revealer () {
            transition_type = Gtk.RevealerTransitionType.SLIDE_DOWN,
            child = list_box
        };

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        box.append (button);
        box.append (list_revealer);
        child = box;

        button.clicked.connect (() => {
            bool open = !list_revealer.reveal_child;
            list_revealer.reveal_child = open;
            arrow_icon.icon_name = open ? "go-down-symbolic" : "go-next-symbolic";
            value_label.visible = !open;
        });
    }

    public void add_item (string item_title, string value) {
        if (options.contains (value)) {
            return;
        }

        var radio = new Gtk.CheckButton.with_label (item_title) {
            group = group,
            hexpand = true,
            focus_on_click = false,
            active = value == selected
        };
        radio.toggled.connect (() => {
            if (radio.active) {
                selected = value;
            }
        });

        options[value] = radio;
        titles[value] = item_title;
        list_box.append (radio);

        if (value == selected) {
            value_label.label = item_title;
        }
    }

    // Closes the option list, so the next popup starts collapsed.
    public void collapse () {
        list_revealer.reveal_child = false;
        arrow_icon.icon_name = "go-next-symbolic";
        value_label.visible = true;
    }

    private void update_selected () {
        var radio = options[_selected];
        if (radio == null) {
            return;
        }

        radio.active = true;
        value_label.label = titles[_selected];
    }
}
