/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.PillButton : Gtk.Button {
    public PillButton (string icon_name, string label) {
        Object (
            child: new Adw.ButtonContent () {
                icon_name = icon_name,
                label = label
            }
        );
    }

    construct {
        add_css_class ("pill");
        add_css_class ("small");
    }
}
